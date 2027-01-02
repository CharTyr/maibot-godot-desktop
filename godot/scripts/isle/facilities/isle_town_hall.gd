extends RefCounted
class_name IsleTownHall
## Resident Services Hall (升级版居民服务处 · 小葵柜台):
##   - Stage 0 (Tent) -> Stage 1 (Resident Services Hall, upgrades at 05:00 once >= 3 villagers & Shop T1)
##   - 16-beat Island Tune (0..15 note values)
##   - 16x16 Island Flag (256 palette indices 0..15 -> ZERO pure black possible!)
##   - 4 Authentic ACNH Island Ordinances (20,000 Bells, 1 active, effective next 05:00, pure integer math!)

const IsleWalletScript = preload("res://scripts/isle/player/isle_wallet.gd")
const IsleNookMilesScript = preload("res://scripts/isle/meta/isle_nook_miles.gd")

const ORDINANCE_FEE: int = 20000
const VALID_ORDINANCES: PackedStringArray = ["", "beautiful", "early_bird", "night_owl", "bell_boom"]

# Carbon's 16 warm zero-black flag colors (guaranteed pure_black_px == 0!)
const FLAG_PALETTE_HEX: PackedStringArray = [
	"#FAF4E6", "#F2DFAB", "#E5816E", "#D26563",
	"#DFB553", "#95B04C", "#68AEA8", "#9CCEE8",
	"#5E7EB2", "#A199B9", "#EED1C6", "#C99862",
	"#876652", "#94A0B0", "#583733", "#422A2D",
]

# 0..12 = Low G..High E scale; 13 = sustain "—"; 14 = rest "·"; 15 = random playful "?"
const DEFAULT_TUNE: Array[int] = [3, 5, 7, 13, 10, 8, 7, 13, 5, 7, 8, 10, 7, 13, 14, 14]
const NOTE_LABELS: PackedStringArray = [
	"低5", "低6", "低7", "1", "2", "3", "4", "5", "6", "7", "高1", "高2", "高3", "-", "·", "?",
]
const NOTE_SEMITONES: Array[int] = [
	-5, -3, -1, 0, 2, 4, 5, 7, 9, 11, 12, 14, 16, -99, -99, 7,
]

var stage: int = 0 # 0 = Service Tent, 1 = Resident Services Hall
var upgrade_pending_day: int = -1
var tune: Array[int] = []
var flag_pixels: PackedInt32Array = PackedInt32Array() # length 256 (16x16), values 0..15
var active_ordinance: String = ""
var pending_ordinance: String = "__none__" # "__none__" = no pending change; "" = repeal
var ordinance_effective_day: int = -1
var _import_errors: Array[String] = []


func _init() -> void:
	reset_fresh(0)


func reset_fresh(_seed: int = 0) -> void:
	stage = 0
	upgrade_pending_day = -1
	tune = DEFAULT_TUNE.duplicate()
	flag_pixels = build_preset_flag(0)
	active_ordinance = ""
	pending_ordinance = "__none__"
	ordinance_effective_day = -1
	_import_errors.clear()


static func build_preset_flag(preset_idx: int) -> PackedInt32Array:
	## 4 Original warm pixel-art 16x16 island emblems (zero pure black!):
	## 0 = 金色麦穗 (Breeze Wheat), 1 = 双湾海浪 (Twin Waves), 2 = 红果苹果 (Sunny Apple), 3 = 星月夜空 (Starry Night)
	var px := PackedInt32Array()
	px.resize(256)
	var p := posmod(preset_idx, 4)
	if p == 0:
		px.fill(0) # Cream bg
		for y in range(16):
			for x in range(16):
				if y == 0 or y == 15 or x == 0 or x == 15:
					px[y * 16 + x] = 6 # Teal border
				elif y >= 11:
					px[y * 16 + x] = 5 # Meadow hill
				elif (x == 7 or x == 8) and y >= 4 and y <= 12:
					px[y * 16 + x] = 4 # Golden wheat stem
				elif (x == 5 or x == 6 or x == 9 or x == 10) and y in [4, 6, 8]:
					px[y * 16 + x] = 1 # Wheat ears
				elif (x == 12 and y == 3) or (x == 11 and y == 4) or (x == 12 and y == 4):
					px[y * 16 + x] = 2 # Coral sun dot
	elif p == 1:
		for y in range(16):
			for x in range(16):
				if y < 7: px[y * 16 + x] = 7 # Sky blue
				elif y < 11: px[y * 16 + x] = 6 if ((x + y) % 4 != 0) else 0 # Teal wave + foam
				else: px[y * 16 + x] = 8 # Harbor navy
				if x >= 10 and x <= 13 and y >= 2 and y <= 5:
					px[y * 16 + x] = 4 # Warm sun
	elif p == 2:
		px.fill(1) # Butter cream
		for y in range(16):
			for x in range(16):
				var dx := float(x) - 7.5
				var dy := float(y) - 9.0
				if dx * dx + dy * dy <= 22.0:
					px[y * 16 + x] = 3 if dx > 1.5 else 2 # Coral/berry apple
				if x == 7 and y >= 3 and y <= 5:
					px[y * 16 + x] = 12 # Stem
				if x >= 8 and x <= 11 and y >= 3 and y <= 4:
					px[y * 16 + x] = 5 # Leaf
	else:
		px.fill(8) # Deep harbor sky
		for y in range(16):
			for x in range(16):
				if y == 0 or y == 15 or x == 0 or x == 15:
					px[y * 16 + x] = 4 # Gold frame
				elif (x == 5 and y == 5) or (x == 6 and y == 4) or (x == 6 and y == 6) or (x == 5 and y == 7) or (x == 4 and y == 5) or (x == 4 and y == 6):
					px[y * 16 + x] = 1 # Crescent moon
				elif (x == 11 and y == 4) or (x == 10 and y == 10) or (x == 4 and y == 12):
					px[y * 16 + x] = 4 # Stars
	return px


func build_flag_image() -> Image:
	var img := Image.create_empty(16, 16, false, Image.FORMAT_RGBA8)
	for y in range(16):
		for x in range(16):
			var idx := clampi(flag_pixels[y * 16 + x] if y * 16 + x < flag_pixels.size() else 0, 0, FLAG_PALETTE_HEX.size() - 1)
			img.set_pixel(x, y, Color.html(FLAG_PALETTE_HEX[idx]))
	return img


func set_tune(new_notes: Array) -> Dictionary:
	if new_notes.size() != 16:
		return {"ok": false, "reason": "bad_tune_length"}
	var clean: Array[int] = []
	for nv in new_notes:
		clean.append(clampi(int(nv), 0, 15))
	tune = clean
	return {"ok": true, "tune": tune.duplicate()}


func set_flag_pixels(new_px: PackedInt32Array) -> Dictionary:
	if new_px.size() != 256:
		return {"ok": false, "reason": "bad_flag_size"}
	var clean := PackedInt32Array()
	clean.resize(256)
	for i in range(256):
		clean[i] = clampi(int(new_px[i]), 0, FLAG_PALETTE_HEX.size() - 1)
	flag_pixels = clean
	return {"ok": true}


func request_hall_upgrade(villager_count: int, shop_stage: int, cur_day_key: int, immediate: bool = false) -> Dictionary:
	if stage >= 1:
		return {"ok": false, "reason": "already_upgraded"}
	if villager_count < 3 or shop_stage < 1:
		return {"ok": false, "reason": "prereq_not_met", "need_villagers": 3, "need_shop_t1": true}
	if immediate:
		stage = 1
		upgrade_pending_day = -1
		return {"ok": true, "stage": 1, "immediate": true}
	upgrade_pending_day = cur_day_key + 1
	return {"ok": true, "scheduled_day": upgrade_pending_day}


func enact_ordinance(ord_id: String, cur_day_key: int, wallet: IsleWalletScript, nook_miles: IsleNookMilesScript = null, immediate_for_test: bool = false, manager_settled := false) -> Dictionary:
	if not (ord_id in VALID_ORDINANCES):
		return {"ok": false, "reason": "invalid_ordinance"}
	if stage < 1 and not manager_settled and not immediate_for_test:
		return {"ok": false, "reason": "need_town_hall"}
	if ord_id == active_ordinance and pending_ordinance == "__none__":
		return {"ok": false, "reason": "already_active"}
	if ord_id == pending_ordinance:
		return {"ok": false, "reason": "already_pending"}
	# Re-selecting the currently active ordinance while another change is pending cancels the pending switch for free.
	if ord_id == active_ordinance and pending_ordinance != "__none__":
		pending_ordinance = "__none__"
		ordinance_effective_day = -1
		return {"ok": true, "active": active_ordinance, "pending": pending_ordinance, "effective_day": -1, "cancelled_pending": true}
	if wallet == null:
		return {"ok": false, "reason": "missing_wallet"}
	if not ord_id.is_empty():
		if not wallet.spend_any(ORDINANCE_FEE):
			return {"ok": false, "reason": "insufficient_bells"}
	if immediate_for_test:
		active_ordinance = ord_id
		pending_ordinance = "__none__"
		ordinance_effective_day = -1
	else:
		pending_ordinance = ord_id
		ordinance_effective_day = cur_day_key + 1
	if nook_miles != null and not ord_id.is_empty():
		nook_miles.record_stat("ordinances_enacted", 1)
	return {"ok": true, "active": active_ordinance, "pending": pending_ordinance, "effective_day": ordinance_effective_day}


func on_day_rollover(day_key: int, villager_count: int, shop_stage: int) -> Dictionary:
	var summary := {"hall_upgraded": false, "ordinance_changed": false, "active_ordinance": active_ordinance}
	if stage == 0:
		if (upgrade_pending_day >= 0 and day_key >= upgrade_pending_day) or (villager_count >= 3 and shop_stage >= 1):
			stage = 1
			upgrade_pending_day = -1
			summary["hall_upgraded"] = true
	if pending_ordinance != "__none__" and day_key >= ordinance_effective_day:
		active_ordinance = pending_ordinance
		pending_ordinance = "__none__"
		ordinance_effective_day = -1
		summary["ordinance_changed"] = true
		summary["active_ordinance"] = active_ordinance
	return summary


# Pure Ordinance Getters (Opus Invariant #4 — live reads, pure integer math!)
func get_shop_hours() -> Vector2i:
	if active_ordinance == "early_bird":
		return Vector2i(7, 22)
	if active_ordinance == "night_owl":
		return Vector2i(8, 23)
	return Vector2i(8, 22)


func is_bell_boom() -> bool:
	return active_ordinance == "bell_boom"


func is_beautiful_island() -> bool:
	return active_ordinance == "beautiful"


func apply_buy_price(base_price: int) -> int:
	if base_price <= 0 or active_ordinance != "bell_boom":
		return base_price
	return int((base_price * 6 + 4) / 5)


func apply_sell_unit_price(unit_price: int) -> int:
	if unit_price <= 0 or active_ordinance != "bell_boom":
		return unit_price
	return int((unit_price * 6) / 5)


func encode_flag_hex() -> String:
	var parts := PackedStringArray()
	for i in range(256):
		var v := clampi(flag_pixels[i] if i < flag_pixels.size() else 0, 0, 15)
		parts.append("%x" % v)
	return "".join(parts)


func decode_flag_hex(hex_s: String) -> PackedInt32Array:
	var out := PackedInt32Array()
	out.resize(256)
	if hex_s.length() != 256:
		return build_preset_flag(0)
	for i in range(256):
		var ch := hex_s.substr(i, 1).to_lower()
		var idx := "0123456789abcdef".find(ch)
		out[i] = clampi(idx if idx >= 0 else 0, 0, 15)
	return out


func to_dict() -> Dictionary:
	return {
		"_v": 1,
		"stage": stage,
		"upgrade_pending_day": upgrade_pending_day,
		"tune": tune.duplicate(),
		"flag_hex": encode_flag_hex(),
		"active_ordinance": active_ordinance,
		"pending_ordinance": pending_ordinance,
		"ordinance_effective_day": ordinance_effective_day,
	}


func _read_strict_int(d: Dictionary, key: String, default_val: int, err_tag: String) -> int:
	if not d.has(key):
		return default_val
	var v: Variant = d[key]
	if v is int:
		return int(v)
	if v is float:
		var fv := float(v)
		if is_nan(fv) or is_inf(fv) or absf(fv) > 9007199254740991.0 or fv != floor(fv):
			_import_errors.append(err_tag)
			return default_val
		return int(fv)
	_import_errors.append(err_tag)
	return default_val


func from_dict(d: Dictionary) -> void:
	reset_fresh(0)
	var raw_stage := _read_strict_int(d, "stage", 0, "invalid_town_hall_stage_type")
	if raw_stage < 0 or raw_stage > 1:
		_import_errors.append("invalid_town_hall_stage")
	stage = clampi(raw_stage, 0, 1)
	upgrade_pending_day = _read_strict_int(d, "upgrade_pending_day", -1, "invalid_upgrade_pending_day")
	if upgrade_pending_day < -1:
		_import_errors.append("invalid_upgrade_pending_day")
	if d.has("tune"):
		var t_in: Variant = d.get("tune")
		if t_in is Array and (t_in as Array).size() == 16:
			tune.clear()
			for nv_v in (t_in as Array):
				var nv := 0
				if nv_v is int:
					nv = int(nv_v)
				elif nv_v is float and not is_nan(float(nv_v)) and not is_inf(float(nv_v)) and float(nv_v) == floor(float(nv_v)):
					nv = int(nv_v)
				else:
					_import_errors.append("invalid_island_tune_note")
				if nv < 0 or nv > 15:
					_import_errors.append("invalid_island_tune_note")
				tune.append(clampi(nv, 0, 15))
		else:
			_import_errors.append("invalid_island_tune_length")
	if d.has("flag_hex"):
		var fh_v: Variant = d.get("flag_hex")
		if fh_v is String and (fh_v as String).length() == 256:
			var fh := fh_v as String
			var hex_ok := true
			for ci in range(256):
				if "0123456789abcdef".find(fh.substr(ci, 1).to_lower()) < 0:
					hex_ok = false
					break
			if not hex_ok:
				_import_errors.append("invalid_island_flag_hex")
			flag_pixels = decode_flag_hex(fh)
		else:
			_import_errors.append("invalid_island_flag_size")
	if d.has("active_ordinance"):
		var ao_v: Variant = d.get("active_ordinance")
		if ao_v is String and (ao_v as String) in VALID_ORDINANCES:
			active_ordinance = ao_v as String
		else:
			_import_errors.append("invalid_ordinance")
	if d.has("pending_ordinance"):
		var po_v: Variant = d.get("pending_ordinance")
		if po_v is String and ((po_v as String) == "__none__" or ((po_v as String) in VALID_ORDINANCES)):
			pending_ordinance = po_v as String
		else:
			_import_errors.append("invalid_pending_ordinance")
	ordinance_effective_day = _read_strict_int(d, "ordinance_effective_day", -1, "invalid_ordinance_effective_day")
	if ordinance_effective_day < -1:
		_import_errors.append("invalid_ordinance_effective_day")


const NOTE_FREQS_HZ: PackedFloat32Array = [
	196.00, 220.00, 246.94, 261.63, 293.66, 329.63, 349.23,
	392.00, 440.00, 493.88, 523.25, 587.33, 659.25,
]
const _NOTE_POOL_VOICES: int = 6
const _NOTE_POOL_META_KEY: StringName = &"_mv_town_hall_note_pool"
const _NOTE_CURSOR_META_KEY: StringName = &"_mv_town_hall_note_cursor"
static var _cached_note_wav_440: AudioStreamWAV = null


static func _get_cached_note_wav_440() -> AudioStreamWAV:
	if _cached_note_wav_440 != null:
		return _cached_note_wav_440
	const SR: int = 22050
	const SAMPLES: int = 22050 # 1.0s @ 22.05 kHz (~44 KB), synthesized once and pitch-shifted via pitch_scale
	const BASE_HZ: float = 440.0
	var pcm := PackedByteArray()
	pcm.resize(SAMPLES * 2)
	for s in range(SAMPLES):
		var t := float(s) / float(SR)
		var env := minf(1.0, t / 0.012) * exp(-t * 2.6)
		var wave := (sin(TAU * BASE_HZ * t) * 0.72 + sin(TAU * BASE_HZ * 2.0 * t) * 0.20 + sin(TAU * BASE_HZ * 3.0 * t) * 0.06) * env * 0.32
		var iv := clampi(int(round(wave * 32767.0)), -32768, 32767)
		pcm[s * 2] = iv & 0xFF
		pcm[s * 2 + 1] = (iv >> 8) & 0xFF
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = SR
	wav.stereo = false
	wav.data = pcm
	_cached_note_wav_440 = wav
	return wav


static func get_note_freq_hz(note_idx: int, step_salt: int = 0) -> float:
	## Exact pitched frequency in Hz for Island Tune steps 0..12 (G3..E5 diatonic); returns 0.0 for sustain (13) / rest (14).
	if note_idx == 15:
		return NOTE_FREQS_HZ[posmod(int(Time.get_ticks_msec() / 17) + step_salt * 5, NOTE_FREQS_HZ.size())]
	if note_idx >= 0 and note_idx < NOTE_FREQS_HZ.size():
		return NOTE_FREQS_HZ[note_idx]
	return 0.0


static func build_tune_playback_events(notes: Array, beat_sec: float = 0.18) -> Array[Dictionary]:
	## Converts a 16-beat Island Tune array into pitched events [{step, note_idx, hz, duration_sec}] honoring sustain (13) & rest (14)!
	var out: Array[Dictionary] = []
	var n := mini(16, notes.size())
	var i := 0
	while i < n:
		var nv := int(notes[i])
		if nv == 14 or nv == 13:
			i += 1
			continue
		var dur := beat_sec
		var j := i + 1
		while j < n and int(notes[j]) == 13:
			dur += beat_sec
			j += 1
		out.append({"step": i, "note_idx": nv, "hz": get_note_freq_hz(nv, i), "duration_sec": dur})
		i = j
	return out


static func play_pitched_note(host: Node, note_idx: int, duration_sec: float = 0.22) -> void:
	## Plays a cached 440 Hz wooden-celesta AudioStreamWAV pitch-shifted via pitch_scale on a bounded 6-voice ring buffer.
	if host == null or not host.is_inside_tree() or DisplayServer.get_name() == "headless":
		return
	var hz := get_note_freq_hz(note_idx)
	if hz <= 0.0:
		return
	var wav := _get_cached_note_wav_440()
	var dur := clampf(duration_sec, 0.12, 3.6)
	var raw_pool: Variant = host.get_meta(_NOTE_POOL_META_KEY, [])
	var pool: Array = []
	if raw_pool is Array:
		for pv in (raw_pool as Array):
			if pv is AudioStreamPlayer and is_instance_valid(pv) and (pv as Node).get_parent() == host:
				pool.append(pv)
	var player: AudioStreamPlayer = null
	if pool.size() < _NOTE_POOL_VOICES:
		player = AudioStreamPlayer.new()
		player.bus = "SFX"
		player.stream = wav
		host.add_child(player)
		pool.append(player)
		host.set_meta(_NOTE_POOL_META_KEY, pool)
		host.set_meta(_NOTE_CURSOR_META_KEY, pool.size() % _NOTE_POOL_VOICES)
	else:
		var cursor := posmod(int(host.get_meta(_NOTE_CURSOR_META_KEY, 0)), pool.size())
		player = pool[cursor] as AudioStreamPlayer
		host.set_meta(_NOTE_CURSOR_META_KEY, (cursor + 1) % pool.size())
	var prev_tw: Variant = player.get_meta(&"_fade_tw", null)
	if prev_tw is Tween and (prev_tw as Tween).is_valid():
		(prev_tw as Tween).kill()
	player.stop()
	player.stream = wav
	player.pitch_scale = clampf(hz / 440.0, 0.25, 4.0)
	player.volume_db = -9.5
	player.play()
	var hold_s := maxf(0.06, dur - 0.05)
	var tw := player.create_tween()
	tw.tween_interval(hold_s)
	tw.tween_property(player, "volume_db", -48.0, 0.05)
	tw.tween_callback(player.stop)
	player.set_meta(&"_fade_tw", tw)


func validate_state() -> Array[String]:
	var errs: Array[String] = []
	for ie in _import_errors:
		errs.append(ie)
	if stage < 0 or stage > 1:
		errs.append("invalid_town_hall_stage")
	if tune.size() != 16:
		errs.append("invalid_island_tune_length")
	if flag_pixels.size() != 256:
		errs.append("invalid_island_flag_size")
	if not (active_ordinance in VALID_ORDINANCES):
		errs.append("invalid_ordinance")
	if pending_ordinance != "__none__" and not (pending_ordinance in VALID_ORDINANCES):
		errs.append("invalid_pending_ordinance")
	return errs
