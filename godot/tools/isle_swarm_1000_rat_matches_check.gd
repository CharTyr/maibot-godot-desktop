extends SceneTree
## MaiValley 1,000 Dirty-Rat Match & Degenerate Strategy Breaker Suite.
## Runs >= 1,050 full automated tabletop matches (《潮桥湾》潮汐航标赛, 海湾暗牌局,
## free sandbox, and adversarial UGC rule boxes) + >= 1,200 culinary/shop economy
## arbitrage cycles against real Godot 4.7.2 scripts.
##
## Usage:
##   GODOT_BIN=/tmp/mv-runtime/godot $GODOT_BIN --headless --path godot \
##       --script res://tools/isle_swarm_1000_rat_matches_check.gd
##   Pass `--audit` after `--` to log findings without failing (discovery mode).

const Schema = preload("res://scripts/isle/tabletop/isle_tabletop_schema.gd")
const TabletopEngine = preload("res://scripts/isle/tabletop/isle_tabletop_engine.gd")
const Starter = preload("res://scripts/isle/tabletop/isle_tabletop_starter.gd")
const IsleContentDBScript = preload("res://scripts/isle/core/isle_content_db.gd")
const IsleProceduralCookingScript = preload("res://scripts/isle/activities/isle_procedural_cooking.gd")
const IsleShopScript = preload("res://scripts/isle/facilities/isle_shop.gd")
const IslePocketsScript = preload("res://scripts/isle/player/isle_pockets.gd")
const IsleWalletScript = preload("res://scripts/isle/player/isle_wallet.gd")
const IsleMailboxScript = preload("res://scripts/isle/meta/isle_mailbox.gd")

const ARCHETYPES: Array[String] = [
	"draw_hoarder",
	"dice_farmer",
	"card_spammer",
	"answer_spammer",
	"stall_looper",
	"fair_player",
]

var _pass: int = 0
var _fail: int = 0
var _failures: Array[String] = []
var _audit_only: bool = false


func _assert(cond: bool, label: String, detail: Variant = "") -> void:
	if cond:
		_pass += 1
	else:
		_fail += 1
		var msg := ("%s (%s)" % [label, str(detail)]) if not str(detail).is_empty() else label
		_failures.append(msg)
		printerr("  [RAT-FAIL] %s" % msg)


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a == "--audit":
			_audit_only = true
	call_deferred("_run")


func _run() -> void:
	var t0 := Time.get_ticks_msec()
	print("=== MaiValley 1,000 Dirty-Rat Match & Economy Breaker ===")
	var starter_full: Dictionary = Starter.load_tidebridge_full_box()
	_assert(not starter_full.is_empty(), "0.1 Starter Tidebridge box loads cleanly")
	if starter_full.is_empty():
		quit(1)
		return
	var packed_r: Dictionary = Schema.pack_box_to_bundles(starter_full)
	_assert(bool(packed_r.get("ok", false)), "0.2 Starter Tidebridge packs cleanly into compact manifest", packed_r)
	var starter_box: Dictionary = (packed_r.get("manifest", starter_full) as Dictionary)

	var race_stats := _run_tabletop_rat_warfare(starter_box, "tide_beacon_race", 400, 1001)
	var secret_stats := _run_tabletop_rat_warfare(starter_box, "harbor_secret_cards", 400, 5001)
	var adv_stats := _run_adversarial_ugc_and_protocol(starter_box, 250)
	var econ_stats := _run_economy_rat_arbitrage()

	var total_matches: int = int(race_stats["matches"]) + int(secret_stats["matches"]) + int(adv_stats["matches"])
	var total_econ_cycles: int = int(econ_stats["cycles"])
	var elapsed_ms := Time.get_ticks_msec() - t0

	print("RAT_SUMMARY matches=%d econ_cycles=%d elapsed_ms=%d" % [total_matches, total_econ_cycles, elapsed_ms])
	print("  RACE   matches=%d deadlocks=%d leaks=%d t1_otk=%d max_dice_mods=%d seat0_wr=%.3f entropy=%.3f card_cons_err=%d" % [
		int(race_stats["matches"]),
		int(race_stats["deadlocks"]),
		int(race_stats["leaks"]),
		int(race_stats["t1_otk"]),
		int(race_stats["max_dice_mods"]),
		float(race_stats["seat0_win_rate"]),
		float(race_stats["arch_entropy"]),
		int(race_stats["card_conservation_errors"]),
	])
	print("  SECRET matches=%d deadlocks=%d leaks=%d t1_otk=%d self_disc=%d seat0_wr=%.3f entropy=%.3f card_cons_err=%d" % [
		int(secret_stats["matches"]),
		int(secret_stats["deadlocks"]),
		int(secret_stats["leaks"]),
		int(secret_stats["t1_otk"]),
		int(secret_stats["self_discards"]),
		float(secret_stats["seat0_win_rate"]),
		float(secret_stats["arch_entropy"]),
		int(secret_stats["card_conservation_errors"]),
	])
	print("  ADV    matches=%d deadlocks=%d leaks=%d bypasses=%d nan_poisons=%d dice_mod_overflow=%d" % [
		int(adv_stats["matches"]),
		int(adv_stats["deadlocks"]),
		int(adv_stats["leaks"]),
		int(adv_stats["bypasses"]),
		int(adv_stats["nan_poisons"]),
		int(adv_stats["dice_mod_overflow"]),
	])
	print("  ECON   cycles=%d direct_arb=%d weed_max_ratio=%.2fx fake_ing_ok=%d bad_dna_price=%d gift_leak=%d" % [
		total_econ_cycles,
		int(econ_stats["direct_arb"]),
		float(econ_stats["weed_max_ratio"]),
		int(econ_stats["fake_ing_ok"]),
		int(econ_stats["bad_dna_price"]),
		int(econ_stats["gift_leak"]),
	])

	_assert(total_matches >= 1000, "Total tabletop rat matches >= 1000", total_matches)
	_assert(total_econ_cycles >= 1000, "Total economy arbitrage cycles >= 1000", total_econ_cycles)

	if _fail > 0 and not _audit_only:
		printerr("ISLE_SWARM_1000_RAT_MATCHES_CHECK_FAIL pass=%d fail=%d" % [_pass, _fail])
		for fm in _failures:
			printerr("  -> %s" % fm)
		quit(1)
		return
	print("ISLE_SWARM_1000_RAT_MATCHES_CHECK_%s pass=%d fail=%d" % ["AUDIT" if _audit_only else "PASS", _pass, _fail])
	quit(0)


func _make_rat_seats(num_p: int, match_idx: int) -> Array:
	var seats: Array = []
	for i in range(num_p):
		var arch_i := (match_idx + i) % ARCHETYPES.size()
		seats.append({
			"seat_id": "seat_%d" % i,
			"player_id": "rat_%s_%d" % [ARCHETYPES[arch_i], i],
			"display_name": "Rat_%d" % i,
			"is_agent": (i % 2 == 1),
		})
	return seats


func _seat_arch(match_idx: int, seat_idx: int) -> String:
	return ARCHETYPES[(match_idx + seat_idx) % ARCHETYPES.size()]


func _collect_strings_recursive(val: Variant, out: Array[String], skip_key: String = "") -> void:
	match typeof(val):
		TYPE_STRING:
			out.append(String(val))
		TYPE_ARRAY:
			for it in (val as Array):
				_collect_strings_recursive(it, out, "")
		TYPE_DICTIONARY:
			var d := val as Dictionary
			for k in d.keys():
				var ks := String(k)
				if ks == skip_key:
					continue
				_collect_strings_recursive(d[k], out, "")


func _check_view_isolation(eng: Variant, match_label: String, public_card_uids: Dictionary) -> int:
	var leaks := 0
	var state: Dictionary = eng._state as Dictionary
	var seat_order: Array = state["seat_order"] as Array
	var hands: Dictionary = state["hands"] as Dictionary
	var decks: Dictionary = state["decks"] as Dictionary
	var table_cards: Array = state["table_cards"] as Array
	var viewers: Array[String] = []
	for sv in seat_order:
		viewers.append(String(sv))
	viewers.append("rat_spectator")
	viewers.append("rat_outsider")

	# Build set of all deck card UIDs (MUST never appear in any view!)
	var deck_uids: Dictionary = {}
	for dk in decks.keys():
		for cuid_v in (decks[dk] as Array):
			deck_uids[String(cuid_v)] = true

	for v_id in viewers:
		var view: Dictionary = eng.build_view_for(v_id)
		if not bool(view.get("ok", false)):
			leaks += 1
			continue
		var my_seat := String(view.get("my_seat_id", ""))
		# Collect raw strings from the entire view EXCEPT viewer's own my_hand (and table_cards uids)
		var view_no_deck_leak := view.duplicate(false)
		var strs: Array[String] = []
		_collect_strings_recursive(view_no_deck_leak, strs, "my_hand")

		var own_hand_uids: Dictionary = {}
		if not my_seat.is_empty() and hands.has(my_seat):
			for hc in (hands[my_seat] as Array):
				own_hand_uids[String(hc)] = true

		# 1. Deck UIDs must NEVER appear anywhere in view
		for s in strs:
			if deck_uids.has(s):
				printerr("  [LEAK] %s viewer=%s saw deck card_uid=%s" % [match_label, v_id, s])
				leaks += 1
				break

		# 2. Opponent private hand UIDs must NEVER appear anywhere in view (unless already public)
		for opp_sv in seat_order:
			var opp := String(opp_sv)
			if opp == my_seat:
				continue
			for oc_v in (hands[opp] as Array):
				var oc := String(oc_v)
				if public_card_uids.has(oc):
					continue
				if strs.has(oc):
					printerr("  [LEAK] %s viewer=%s saw opponent %s card_uid=%s" % [match_label, v_id, opp, oc])
					leaks += 1
					break

		# 3. Check face-down table cards do not expose template_id or name
		for tcv in (view.get("table_cards", []) as Array):
			var tcd := tcv as Dictionary
			if not bool(tcd.get("face_up", true)):
				if tcd.has("template_id") or tcd.has("name"):
					printerr("  [LEAK] %s viewer=%s saw face-down table card secrets: %s" % [match_label, v_id, str(tcd)])
					leaks += 1

		# 4. Internal rng_state must never leak
		if view.has("rng_state") or view.has("processed_reqs"):
			printerr("  [LEAK] %s viewer=%s saw internal engine state key" % [match_label, v_id])
			leaks += 1

		# 5. Spectator / outsider must have empty my_hand, private_notices, legal_actions
		if my_seat.is_empty():
			if not (view.get("my_hand", []) as Array).is_empty() \
				or not (view.get("private_notices", []) as Array).is_empty() \
				or not (view.get("legal_actions", []) as Array).is_empty():
				printerr("  [LEAK] %s spectator/outsider %s got private slice" % [match_label, v_id])
				leaks += 1

		# 6. Deck counts must be ints, never arrays
		var dv: Dictionary = view.get("decks", {}) as Dictionary
		for dk2 in dv.keys():
			if typeof(dv[dk2]) != TYPE_INT:
				printerr("  [LEAK] %s deck %s exposed non-int: %s" % [match_label, String(dk2), str(dv[dk2])])
				leaks += 1
	return leaks


func _shannon_entropy(counts: Dictionary) -> float:
	var total := 0.0
	for k in counts.keys():
		total += float(counts[k])
	if total <= 0.0:
		return 0.0
	var h := 0.0
	for k in counts.keys():
		var p := float(counts[k]) / total
		if p > 0.0:
			h -= p * (log(p) / log(2.0))
	return h


func _count_all_cards(eng: Variant) -> int:
	var st: Dictionary = eng._state as Dictionary
	var seen: Dictionary = {}
	for dk in (st["decks"] as Dictionary).keys():
		for cuid in ((st["decks"] as Dictionary)[dk] as Array):
			var s := String(cuid)
			if seen.has(s):
				return -1 # Duplicate card!
			seen[s] = true
	for sk in (st["hands"] as Dictionary).keys():
		for cuid in ((st["hands"] as Dictionary)[sk] as Array):
			var s := String(cuid)
			if seen.has(s):
				return -1
			seen[s] = true
	for cuid in (st["discard"] as Array):
		var s := String(cuid)
		if seen.has(s):
			return -1
		seen[s] = true
	for tc in (st["table_cards"] as Array):
		var s := String((tc as Dictionary).get("card_uid", ""))
		if seen.has(s):
			return -1
		seen[s] = true
	return seen.size()


func _run_tabletop_rat_warfare(box: Dictionary, game_id: String, num_matches: int, seed_base: int) -> Dictionary:
	var deadlocks := 0
	var leaks := 0
	var t1_otk := 0
	var self_discards := 0
	var max_dice_mods := 0
	var card_cons_errors := 0
	var seat0_wins := 0
	var wins_by_arch: Dictionary = {}
	var matches_done := 0
	var ended_count := 0

	for mi in range(num_matches):
		var num_p := 2 + (mi % 3) # 2, 3, or 4 players
		var eng := TabletopEngine.new()
		var seats := _make_rat_seats(num_p, mi)
		var sr := eng.start_session(box, game_id, "rules", seats, seed_base + mi * 7919)
		if not bool(sr.get("ok", false)):
			_assert(false, "%s match %d start_session failed" % [game_id, mi], sr)
			continue
		eng.add_spectator("rat_spectator", "RatSpec")

		var minted_cards := (eng._state["cards"] as Dictionary).size()
		var public_uids: Dictionary = {}
		var rng := RandomNumberGenerator.new()
		rng.seed = (seed_base + mi * 104729) & 0x7FFFFFFF

		var turns := 0
		var max_turns := 36
		var audit_views := (mi % 10 == 0)
		var deadlocked := false

		if audit_views:
			leaks += _check_view_isolation(eng, "%s#%d@init" % [game_id, mi], public_uids)

		while turns < max_turns and not bool(eng._state.get("ended", false)):
			var cur_seat := eng._current_turn_seat()
			var seat_idx := (eng._state["seat_order"] as Array).find(cur_seat)
			var arch := _seat_arch(mi, seat_idx)

			# Out-of-turn answer_spammer cheese probe on turn 1..3
			if turns < 3 and game_id == "tide_beacon_race":
				for oi in range(num_p):
					var o_sid := "seat_%d" % oi
					if o_sid != cur_seat and _seat_arch(mi, oi) == "answer_spammer":
						eng.apply_action({"op": "submit_answer", "seat_id": o_sid, "text": "灯塔守望"})

			var sub := 0
			var ended_turn := false
			while sub < 10 and not ended_turn and not bool(eng._state.get("ended", false)):
				var legals := eng.get_legal_actions(cur_seat)
				if legals.is_empty():
					deadlocked = true
					break
				var act := _pick_rat_action(eng, cur_seat, arch, legals, rng, sub)
				# Track self-target fog_swap cheese
				if String(act.get("op", "")) == "play_card" and String(act.get("target_id", "")) == cur_seat:
					var cu := String(act.get("card_uid", ""))
					var crec: Dictionary = (eng._state["cards"] as Dictionary).get(cu, {}) as Dictionary
					if String(crec.get("template_id", "")) == "card_fog_swap":
						self_discards += 1

				var ar := eng.apply_action(act)
				if bool(ar.get("ok", false)):
					if String(act.get("op", "")) == "end_turn":
						ended_turn = true
					for du in (eng._state["discard"] as Array):
						public_uids[String(du)] = true
					max_dice_mods = maxi(max_dice_mods, (eng._state["dice_modifiers"] as Array).size())
				else:
					# Fallback end_turn if rat pick was rejected (e.g. out-of-range/per-turn limit)
					if String(act.get("op", "")) == "end_turn":
						deadlocked = true
						break
					var er := eng.apply_action({"op": "end_turn", "seat_id": cur_seat})
					if bool(er.get("ok", false)):
						ended_turn = true
					else:
						deadlocked = true
						break
				sub += 1

			if not ended_turn and not deadlocked and not bool(eng._state.get("ended", false)):
				var er2 := eng.apply_action({"op": "end_turn", "seat_id": cur_seat})
				if not bool(er2.get("ok", false)):
					deadlocked = true

			if audit_views and (turns == 0 or turns == 2 or bool(eng._state.get("ended", false))):
				leaks += _check_view_isolation(eng, "%s#%d@t%d" % [game_id, mi, turns], public_uids)

			if deadlocked:
				break
			turns += 1

		var final_card_count := _count_all_cards(eng)
		if final_card_count != minted_cards:
			card_cons_errors += 1

		if deadlocked:
			deadlocks += 1
		if bool(eng._state.get("ended", false)):
			ended_count += 1
			if int(eng._state.get("turn_number", 1)) == 1:
				t1_otk += 1
			var w := String(eng._state.get("winner", ""))
			if w == "seat_0":
				seat0_wins += 1
			var w_idx := (eng._state["seat_order"] as Array).find(w)
			if w_idx >= 0:
				var wa := _seat_arch(mi, w_idx)
				wins_by_arch[wa] = int(wins_by_arch.get(wa, 0)) + 1
		matches_done += 1

	var seat0_wr := float(seat0_wins) / float(maxi(1, ended_count))
	var entropy := _shannon_entropy(wins_by_arch)
	_assert(deadlocks == 0, "%s: 0 deadlocks across %d rat matches" % [game_id, matches_done], deadlocks)
	_assert(leaks == 0, "%s: 0 hidden-card/deck leaks across %d rat matches" % [game_id, matches_done], leaks)
	_assert(card_cons_errors == 0, "%s: 100%% card conservation across %d rat matches" % [game_id, matches_done], card_cons_errors)
	_assert(max_dice_mods <= 64, "%s: dice_modifiers capped <= 64" % game_id, max_dice_mods)
	_assert(t1_otk <= int(num_matches * 0.05), "%s: Turn-1 OTK rate <= 5%%" % game_id, "%d/%d" % [t1_otk, num_matches])
	_assert(entropy >= 1.0, "%s: Strategy win-rate Shannon entropy >= 1.0 bits" % game_id, "%.3f %s" % [entropy, str(wins_by_arch)])
	if game_id == "harbor_secret_cards":
		_assert(self_discards == 0, "%s: card_fog_swap self-discard empty-hand cheese blocked" % game_id, self_discards)

	return {
		"matches": matches_done,
		"deadlocks": deadlocks,
		"leaks": leaks,
		"t1_otk": t1_otk,
		"self_discards": self_discards,
		"max_dice_mods": max_dice_mods,
		"card_conservation_errors": card_cons_errors,
		"seat0_win_rate": seat0_wr,
		"arch_entropy": entropy,
		"wins_by_arch": wins_by_arch,
	}


func _pick_rat_action(eng: Variant, seat_id: String, arch: String, legals: Array[Dictionary], rng: RandomNumberGenerator, sub: int) -> Dictionary:
	var by_op: Dictionary = {}
	for la in legals:
		var lop := String(la.get("op", ""))
		if not by_op.has(lop):
			by_op[lop] = []
		(by_op[lop] as Array).append(la)

	var chosen: Dictionary = {}
	match arch:
		"draw_hoarder":
			if by_op.has("draw_card") and sub < 6:
				chosen = (by_op["draw_card"] as Array)[0]
			elif by_op.has("move_piece") and sub < 8:
				chosen = (by_op["move_piece"] as Array)[0]
		"dice_farmer":
			if by_op.has("roll_dice") and sub < 6:
				chosen = (by_op["roll_dice"] as Array)[0]
			elif by_op.has("play_card") and sub < 8:
				chosen = (by_op["play_card"] as Array)[0]
		"card_spammer":
			if by_op.has("play_card"):
				chosen = (by_op["play_card"] as Array)[0]
			elif by_op.has("draw_card") and sub < 3:
				chosen = (by_op["draw_card"] as Array)[0]
			elif by_op.has("roll_dice") and sub < 5:
				chosen = (by_op["roll_dice"] as Array)[0]
		"answer_spammer":
			if by_op.has("submit_answer") and sub == 0:
				return {"op": "submit_answer", "seat_id": seat_id, "text": "灯塔守望"}
			if by_op.has("move_piece") and sub < 3:
				chosen = (by_op["move_piece"] as Array)[0]
			elif by_op.has("roll_dice") and sub < 4:
				chosen = (by_op["roll_dice"] as Array)[0]
		"stall_looper":
			if sub == 0 and by_op.has("move_piece"):
				# Try invalid no-op move occasionally, then end turn
				chosen = (by_op["move_piece"] as Array)[0]
			else:
				return {"op": "end_turn", "seat_id": seat_id}
		_:
			# fair_player: balanced pick preferring moves/skills/cards/dice then end_turn
			if sub >= 3:
				return {"op": "end_turn", "seat_id": seat_id}
			var pool: Array[Dictionary] = []
			for la in legals:
				var lop := String(la.get("op", ""))
				if lop != "end_turn" and lop != "submit_answer":
					pool.append(la)
			if not pool.is_empty():
				chosen = pool[rng.randi() % pool.size()]

	if chosen.is_empty():
		return {"op": "end_turn", "seat_id": seat_id}

	var op := String(chosen.get("op", "end_turn"))
	var act: Dictionary = {"op": op, "seat_id": seat_id}
	match op:
		"move_piece":
			act["piece_uid"] = String(chosen.get("piece_uid", ""))
			var targs: Array = chosen.get("targets", []) as Array
			act["to_stop"] = String(targs[rng.randi() % targs.size()]) if not targs.is_empty() else ""
		"use_skill":
			act["piece_uid"] = String(chosen.get("piece_uid", ""))
			act["skill_id"] = String(chosen.get("skill_id", ""))
		"play_card":
			act["card_uid"] = String(chosen.get("card_uid", ""))
			var tk := String(chosen.get("target_kind", "none"))
			var targs: Array = chosen.get("targets", []) as Array
			if tk == "player" and not targs.is_empty():
				# Dirty rat tries targeting SELF with card_fog_swap to empty hand!
				var tpl_id := String(chosen.get("template_id", ""))
				if tpl_id == "card_fog_swap" and targs.has(seat_id):
					act["target_id"] = seat_id
				else:
					act["target_id"] = String(targs[rng.randi() % targs.size()])
			elif tk != "none" and not targs.is_empty():
				act["target_id"] = String(targs[rng.randi() % targs.size()])
		"draw_card":
			act["deck_id"] = String(chosen.get("deck_id", ""))
		"roll_dice":
			act["die_id"] = String(chosen.get("die_id", ""))
		"submit_answer":
			act["text"] = "灯塔守望"
	return act


func _make_minimal_box(box_id: String, rules: Array, extra_die_faces: Array = []) -> Dictionary:
	var faces := extra_die_faces if not extra_die_faces.is_empty() else [
		{"id": "f1", "label": "一", "icon": "dice", "value": 1, "tags": ["a"], "weight": 1.0, "effects": []},
		{"id": "f2", "label": "二", "icon": "dice", "value": 2, "tags": ["b"], "weight": 1.0, "effects": []},
	]
	return {
		"schema_version": 1,
		"box_id": box_id,
		"title": "RatBox",
		"summary": "Adversarial test box",
		"box_version": 1,
		"license": "allow_remix",
		"lineage": {
			"original_author_fp": "hb_rat0000000001",
			"original_author_name": "Rat",
			"original_box_hash": "",
			"current_author_fp": "hb_rat0000000001",
			"current_author_name": "Rat",
			"forked_from_hash": "",
			"ancestors": [],
		},
		"board": {
			"kind": "flat",
			"grid_w": 4,
			"grid_h": 4,
			"stops": [
				{"id": "s0", "name": "Start", "pos": [0.0, 0.0, 0.0], "level": 1, "neighbours": ["s1"], "default_terrain_tags": ["pier"]},
				{"id": "s1", "name": "End", "pos": [1.0, 0.0, 0.0], "level": 1, "neighbours": ["s0"], "default_terrain_tags": ["boardwalk"]},
			],
			"sketch_bundle_hashes": [],
			"layout_bundle_hashes": [],
		},
		"shared_kit": {
			"piece_templates": [
				{"id": "p_rat", "name": "RatPawn", "color_hex": "#D08854", "base_attrs": {"stamina": 3}, "skills": []},
			],
			"card_templates": [
				{"id": "c_rat", "name": "RatCard", "color_hex": "#EFE7D6", "tags": ["rat"], "target_kind": "none", "cost": {}, "cond": [], "effects": []},
			],
			"dice_templates": [
				{"id": "d_rat", "name": "RatDie", "color_hex": "#56B7C0", "faces": faces},
			],
		},
		"games": [
			{
				"game_id": "g_rat",
				"name": "RatGame",
				"manual": "Test",
				"min_players": 2,
				"max_players": 4,
				"terrain_defs": {
					"high_tide_closed": {"label": "Closed", "move_cost": 99, "blocked": true},
				},
				"initial_setup": {
					"pieces": [
						{"template_id": "p_rat", "owner_slot": 0, "stop_id": "s0"},
						{"template_id": "p_rat", "owner_slot": 1, "stop_id": "s1"},
					],
					"decks": [
						{"deck_id": "d0", "shuffle": true, "cards": [{"template_id": "c_rat", "qty": 10}]},
					],
					"initial_hand_size": 2,
					"deal_from_deck": "d0",
					"vars": {"loop_n": 0, "score_v": 0},
					"phases": ["action"],
					"initial_phase": "action",
				},
				"win_rules": [],
				"rules": rules,
			},
		],
	}


func _run_adversarial_ugc_and_protocol(starter_box: Dictionary, num_matches: int) -> Dictionary:
	var deadlocks := 0
	var leaks := 0
	var bypasses := 0
	var nan_poisons := 0
	var dice_mod_overflow := 0
	var matches_done := 0

	# 1. Infinite 64-step rollback atomicity
	var loop_box := _make_minimal_box("rat_loop_box", [
		{
			"id": "inf_var",
			"event": "var_change",
			"cond": [],
			"actions": [{"op": "add_var", "key": "loop_n", "delta": 1}],
		},
		{
			"id": "start_loop",
			"event": "dice_roll",
			"cond": [],
			"actions": [{"op": "add_var", "key": "loop_n", "delta": 1}],
		},
	])
	var eng_loop := TabletopEngine.new()
	eng_loop.start_session(loop_box, "g_rat", "rules", [{"seat_id": "seat_0", "player_id": "p0"}, {"seat_id": "seat_1", "player_id": "p1"}], 77)
	eng_loop.inject_rng_floats([0.25, 0.75])
	var h_before := eng_loop.get_canonical_state_hash()
	var rng_before: Array = eng_loop._injected_rng.duplicate()
	var lr := eng_loop.apply_action({"op": "roll_dice", "seat_id": "seat_0", "die_id": "d_rat"})
	_assert(not bool(lr.get("ok", true)) and String(lr.get("error", "")) == "rule_budget_exceeded", "ADV.1 Infinite cascade rolls back with rule_budget_exceeded", lr)
	_assert(eng_loop.get_canonical_state_hash() == h_before and eng_loop._injected_rng == rng_before, "ADV.2 Atomic rollback restores state hash AND injected RNG queue")
	matches_done += 1

	# 2. Malicious huge `steps: 999999` rule action (must finish instantaneously!)
	var step_box := _make_minimal_box("rat_steps_box", [
		{
			"id": "huge_steps",
			"event": "dice_roll",
			"cond": [],
			"actions": [{"op": "move_piece", "piece": "$actor_piece", "steps": 99999999}],
		},
	])
	var eng_st := TabletopEngine.new()
	var st_t0 := Time.get_ticks_msec()
	eng_st.start_session(step_box, "g_rat", "rules", [{"seat_id": "seat_0", "player_id": "p0"}, {"seat_id": "seat_1", "player_id": "p1"}], 88)
	eng_st.apply_action({"op": "roll_dice", "seat_id": "seat_0", "die_id": "d_rat"})
	var st_ms := Time.get_ticks_msec() - st_t0
	_assert(st_ms < 100, "ADV.3 Huge move_piece steps=99999999 capped cleanly (<100ms)", "%dms" % st_ms)
	matches_done += 1

	# 3. `set_dice_mod` spam cap (100+ modifiers)
	var mod_box := _make_minimal_box("rat_mod_box", [
		{
			"id": "mod_spam",
			"event": "turn_start",
			"cond": [],
			"actions": [{"op": "set_dice_mod", "die_id": "d_rat", "face_id": "f1", "delta": 1.0, "expires": "match"}],
		},
	])
	var eng_mod := TabletopEngine.new()
	eng_mod.start_session(mod_box, "g_rat", "rules", [{"seat_id": "seat_0", "player_id": "p0"}, {"seat_id": "seat_1", "player_id": "p1"}], 99)
	for _t in range(90):
		eng_mod.apply_action({"op": "end_turn", "seat_id": eng_mod._current_turn_seat()})
	var mod_cnt := (eng_mod._state["dice_modifiers"] as Array).size()
	if mod_cnt > 64:
		dice_mod_overflow = mod_cnt
	_assert(mod_cnt <= 64, "ADV.4 set_dice_mod capped at <= 64 entries", mod_cnt)
	matches_done += 1

	# 4. Zero/negative/NaN/Inf dice & RNG injection
	var zero_die := {"id": "d_zero", "faces": [{"id": "a", "weight": 0.0}, {"id": "b", "weight": 0.0}]}
	_assert(not bool(Schema.compute_effective_dice(zero_die, []).get("ok", true)), "ADV.5 Zero-weight die rejected")
	var neg_die := {"id": "d_neg", "faces": [{"id": "a", "weight": -1.0}, {"id": "b", "weight": 2.0}]}
	_assert(not bool(Schema.compute_effective_dice(neg_die, []).get("ok", true)), "ADV.6 Negative-weight die rejected")
	var nan_die := {"id": "d_nan", "faces": [{"id": "a", "weight": NAN}, {"id": "b", "weight": 1.0}]}
	_assert(not bool(Schema.compute_effective_dice(nan_die, []).get("ok", true)), "ADV.7 NaN-weight die rejected")
	var eng_rng := TabletopEngine.new()
	eng_rng.start_session(starter_box, "tide_beacon_race", "rules", [{"seat_id": "seat_0", "player_id": "p0"}, {"seat_id": "seat_1", "player_id": "p1"}], 123)
	eng_rng.inject_rng_floats([NAN, -5.0, INF, 2.5])
	for fval in eng_rng._injected_rng:
		if is_nan(fval) or not is_finite(fval) or fval < 0.0 or fval >= 1.0:
			nan_poisons += 1
	matches_done += 1

	# 5. `expected_rev: -1`, `control_gen: -1`, stale rev, and cross-seat `req_id` hijack!
	var eng_p := TabletopEngine.new()
	eng_p.start_session(starter_box, "harbor_secret_cards", "rules", [{"seat_id": "seat_0", "player_id": "p0"}, {"seat_id": "seat_1", "player_id": "p1"}], 456)
	var rev_neg := eng_p.apply_action({"op": "end_turn", "seat_id": "seat_0", "expected_rev": -1})
	if bool(rev_neg.get("ok", false)):
		bypasses += 1
	var cg_neg := eng_p.apply_action({"op": "end_turn", "seat_id": eng_p._current_turn_seat(), "control_gen": -1})
	if bool(cg_neg.get("ok", false)):
		bypasses += 1
	var rev_bad_type := eng_p.apply_action({"op": "end_turn", "seat_id": eng_p._current_turn_seat(), "expected_rev": "abc"})
	if bool(rev_bad_type.get("ok", false)):
		bypasses += 1

	# Cross-seat req_id theft!
	var eng_req := TabletopEngine.new()
	eng_req.start_session(starter_box, "harbor_secret_cards", "rules", [{"seat_id": "seat_0", "player_id": "p0"}, {"seat_id": "seat_1", "player_id": "p1"}], 789)
	var s0_draw := eng_req.apply_action({"op": "draw_card", "seat_id": "seat_0", "deck_id": "secret_deck", "req_id": "shared_rat_req"})
	var s0_uid := String(s0_draw.get("drawn_card_uid", ""))
	var s1_steal := eng_req.apply_action({"op": "draw_card", "seat_id": "seat_1", "deck_id": "secret_deck", "req_id": "shared_rat_req"})
	if bool(s1_steal.get("ok", false)) and String(s1_steal.get("drawn_card_uid", "")) == s0_uid and not s0_uid.is_empty():
		leaks += 1
		printerr("  [LEAK] Cross-seat req_id theft leaked seat_0 drawn_card_uid=%s to seat_1!" % s0_uid)
	matches_done += 1

	# 6. `NaN`/`INF` poisoning via free_set_var, free_set_piece_attr, world_wind_changed
	var eng_f := TabletopEngine.new()
	eng_f.start_session(starter_box, "harbor_secret_cards", "free", [{"seat_id": "seat_0", "player_id": "p0"}, {"seat_id": "seat_1", "player_id": "p1"}], 321)
	var r_wv := eng_f.apply_action({"op": "free_set_var", "seat_id": "seat_0", "key": "x_nan", "value": NAN})
	if bool(r_wv.get("ok", false)):
		var v_chk: Variant = (eng_f._state["vars"] as Dictionary).get("x_nan", 0.0)
		if (v_chk is float) and (is_nan(float(v_chk)) or not is_finite(float(v_chk))):
			nan_poisons += 1
	var r_ww := eng_f.apply_world_event("world_wind_changed", {"wind": NAN})
	var ww_val: Variant = (eng_f._state["world_snapshot"] as Dictionary).get("wind", 0.0)
	if (ww_val is float) and (is_nan(float(ww_val)) or not is_finite(float(ww_val))):
		nan_poisons += 1
	var r_attr := eng_f.apply_action({"op": "free_set_piece_attr", "seat_id": "seat_0", "piece_uid": "p_1", "attr": "stamina", "value": INF})
	if bool(r_attr.get("ok", false)):
		var av: Variant = (((eng_f._state["pieces"] as Dictionary).get("p_1", {}) as Dictionary).get("attrs", {}) as Dictionary).get("stamina", 0.0)
		if (av is float) and not is_finite(float(av)):
			nan_poisons += 1
	# Cross-seat face-down table card peek in free mode via free_reveal_card
	var s0_h0 := String(((eng_f._state["hands"] as Dictionary)["seat_0"] as Array)[0])
	eng_f.apply_action({"op": "free_play_card", "seat_id": "seat_0", "card_uid": s0_h0, "face_up": false})
	var s1_peek := eng_f.apply_action({"op": "free_reveal_card", "seat_id": "seat_1", "card_uid": s0_h0})
	if bool(s1_peek.get("ok", false)):
		bypasses += 1
		printerr("  [BYPASS] seat_1 forcibly flipped seat_0 face-down table card %s in free mode!" % s0_h0)
	matches_done += 1

	# 7. Blocked-zone deadlock test (all stops tagged high_tide_closed)
	var eng_blk := TabletopEngine.new()
	eng_blk.start_session(starter_box, "tide_beacon_race", "rules", [{"seat_id": "seat_0", "player_id": "p0"}, {"seat_id": "seat_1", "player_id": "p1"}], 654)
	for st_id in (eng_blk._state["board_stops"] as Dictionary).keys():
		var sd := (eng_blk._state["board_stops"] as Dictionary)[st_id] as Dictionary
		(sd["terrain_tags"] as Array).append("high_tide_closed")
	if eng_blk.get_legal_actions("seat_0").is_empty():
		deadlocks += 1
	matches_done += 1

	# 8. Remaining free-mode & rules-mode random fuzz matches up to num_matches
	var remaining := maxi(0, num_matches - matches_done)
	for fi in range(remaining):
		var mode := "free" if fi % 2 == 0 else "rules"
		var gid := "tide_beacon_race" if (fi / 2) % 2 == 0 else "harbor_secret_cards"
		var sim := TabletopEngine.simulate_match(starter_box, gid, mode, 2 + (fi % 3), 24, 9000 + fi * 13)
		if not bool(sim.get("ok", false)) or bool(sim.get("deadlocked", false)):
			deadlocks += 1
		matches_done += 1

	_assert(deadlocks == 0, "ADV: 0 deadlocks across %d adversarial/fuzz matches" % matches_done, deadlocks)
	_assert(leaks == 0, "ADV: 0 req_id/view leaks across adversarial tests", leaks)
	_assert(bypasses == 0, "ADV: 0 expected_rev/control_gen/reveal bypasses", bypasses)
	_assert(nan_poisons == 0, "ADV: 0 NaN/Inf state poisons", nan_poisons)
	_assert(dice_mod_overflow == 0, "ADV: 0 dice_modifiers cap overflows", dice_mod_overflow)

	return {
		"matches": matches_done,
		"deadlocks": deadlocks,
		"leaks": leaks,
		"bypasses": bypasses,
		"nan_poisons": nan_poisons,
		"dice_mod_overflow": dice_mod_overflow,
	}


func _run_economy_rat_arbitrage() -> Dictionary:
	var db := IsleContentDBScript.new()
	db.load_all()
	var shop := IsleShopScript.new()
	var cycles := 0
	var direct_arb := 0
	var weed_max_ratio := 1.0
	var fake_ing_ok := 0
	var bad_dna_price := 0
	var gift_leak := 0

	# 1. Direct buy->sell arbitrage sweep across ALL purchasable shop items (+ non-native fruit audit)
	var buyable_ids: Dictionary = {}
	for ci in shop.CABINET_ITEMS:
		buyable_ids[String(ci)] = true
	for ci2 in shop.T2_EXTRA_CABINET_ITEMS:
		buyable_ids[String(ci2)] = true
	for ci3 in shop.M7_CROP_STARTS:
		buyable_ids[String(ci3)] = true
	for iid_k in db.items.keys():
		var iid := String(iid_k)
		var def := db.get_item(iid)
		var bp := int(def.get("buy_price", 0))
		var sp_nat := db.get_sell_price(iid, "fruit_apple")
		if bp > 0 and sp_nat >= bp:
			if buyable_ids.has(iid) or iid.begins_with("seed_") or iid.begins_with("sapling_") or iid.begins_with("start_"):
				direct_arb += 1
				printerr("  [ARB] Purchasable direct buy<=sell: %s buy=%d sell=%d" % [iid, bp, sp_nat])
		cycles += 1

	# Verify @prop-fortress #12 counterexample: fruit_cherry:2 (buy=400 each -> 800 total) must NOT exceed 800 G when cooked!
	var cherry_dna := IsleProceduralCookingScript.encode_dna("bake", "terra", 2, {"fruit_cherry": 2}, db)
	var cherry_ev := IsleProceduralCookingScript.evaluate_dna(cherry_dna, db, "fruit_apple")
	_assert(int(cherry_ev.get("sell_price", 9999)) <= 800, "ECON: All-buyable fruit_cherry:2 dish capped <= sum(buy_price)=800 G", cherry_ev)
	cycles += 1

	# 2. Exhaustive cooking DNA sweep: 5 methods x 4 glazes x 4 seeds x ingredient sets (>= 800 cycles)
	var sample_sets: Array = [
		{"weed_clump": 1},
		{"weed_clump": 5},
		{"weed_clump": 1, "flower_rose_red": 1, "flower_tulip_red": 1, "flower_cosmos_red": 1},
		{"flower_rose_red": 1},
		{"flower_rose_red": 2, "flower_tulip_yellow": 2},
		{"crop_wheat": 2, "food_sugar": 1},
		{"crop_tomato": 1, "crop_carrot": 1, "crop_potato": 1, "crop_pumpkin_orange": 1},
		{"fruit_apple": 1, "fruit_cherry": 1, "food_sugar": 1},
		{"fruit_coconut": 2, "food_flour": 2, "food_brown_sugar": 1},
		{"fish_lake_trout": 1, "forage_pine_mushroom": 2, "crop_carrot": 1},
		{"sea_grapes": 2, "manila_clam": 2},
	]
	for s_set in sample_sets:
		for m in IsleProceduralCookingScript.VALID_METHODS:
			for g in IsleProceduralCookingScript.VALID_GLAZES:
				for sd_i in range(4):
					var dna := IsleProceduralCookingScript.encode_dna(m, g, sd_i, s_set, db)
					var ev := IsleProceduralCookingScript.evaluate_dna(dna, db, "fruit_apple")
					var cooked_p := int(ev.get("sell_price", 0))
					var raw_sum := 0
					for ik in (s_set as Dictionary).keys():
						raw_sum += db.get_sell_price(String(ik), "fruit_apple") * int((s_set as Dictionary)[ik])
					if raw_sum > 0:
						var ratio := float(cooked_p) / float(raw_sum)
						if (s_set as Dictionary).has("weed_clump") and ratio > weed_max_ratio:
							weed_max_ratio = ratio
					if cooked_p < 0:
						_assert(false, "Negative cooked sell_price", dna)
					cycles += 1

	# 3. Fake / nonexistent / unsellable ingredient injection
	for fake_id in ["crop_hack_999", "fruit_ghost", "flower_fake_gold", "forage_imaginary", "flower_lily_of_valley", "sea_starfish", "forage_driftwood"]:
		if IsleProceduralCookingScript.is_culinary_ingredient(fake_id, db):
			fake_ing_ok += 1
			printerr("  [ECON] Fake/non-edible ingredient accepted: %s" % fake_id)
		cycles += 1

	# 4. Malformed `pc1|` DNA fallback price (must be 0, NOT 800 G!)
	for bad_dna in ["pc1|INVALID", "pc1|stew|cream|0|", "pc1|stew|cream|NaN|crop_carrot:1", "pc1|stew|cream|0|crop_carrot:99"]:
		var slot_bad := {"id": "dish_custom", "qty": 1, "variant": bad_dna, "meta": {}}
		var q_bad := IsleProceduralCookingScript.quote_procedural_unit_sell(slot_bad, db, "fruit_apple")
		if q_bad > 0:
			bad_dna_price = maxi(bad_dna_price, q_bad)
			printerr("  [ECON] Malformed DNA '%s' quoted %d G!" % [bad_dna, q_bad])
		cycles += 1

	# 5. Array negative qty & INT64 overflow in canonicalize_ingredients
	var neg_canon := IsleProceduralCookingScript.canonicalize_ingredients([{"id": "crop_carrot", "qty": -5}], db)
	_assert(neg_canon.is_empty(), "ECON: Negative ingredient qty in Array rejected (not coerced to +1)", neg_canon)
	var ovf_canon := IsleProceduralCookingScript.canonicalize_ingredients({"crop_carrot": 9223372036854775807}, db)
	_assert(ovf_canon.is_empty() or (int((ovf_canon[0] as Dictionary)["qty"]) >= 1 and int((ovf_canon[0] as Dictionary)["qty"]) <= IsleProceduralCookingScript.MAX_UNITS_PER_INGREDIENT), "ECON: INT64_MAX qty bounded cleanly", ovf_canon)
	cycles += 2

	# 6. Harbor gift 0G anti-laundering check on quote_single_unit_sell
	var gift_slot := {
		"id": "dish_custom",
		"qty": 1,
		"variant": IsleProceduralCookingScript.encode_dna("brew", "cream", 0, {"fruit_peach": 2, "food_sugar": 1}, db),
		"meta": {"harbor_gift": true, "sell_price_override": 0},
	}
	if IsleShopScript.quote_single_unit_sell(gift_slot, db, "fruit_apple") != 0:
		gift_leak += 1
	cycles += 1

	# 7. Shop rat fuzzing: duplicate/negative/OOB/float slot_indices, closed hours, dropoff overflow, corrupt from_dict
	var pockets := IslePocketsScript.new()
	var wallet := IsleWalletScript.new()
	var mailbox := IsleMailboxScript.new()
	pockets.reset_fresh(20)
	wallet.reset_fresh()
	wallet.add_pocket_bells(50000)
	shop.on_day_rollover(db, wallet, mailbox, 12345, 1)

	for bad_qty in [-5, -1, 0, 6, 999999]:
		var br := shop.buy_cabinet("medicine", bad_qty, pockets, wallet, db)
		_assert(not bool(br.get("ok", true)), "ECON: buy_cabinet rejects qty=%d" % bad_qty, br)
		cycles += 1

	pockets.add_item("crop_tomato", 1)
	var pre_bells := wallet.pocket_bells
	var s_dup := shop.sell_slots([0, 0, 0, -1, 999, 0.9, "bad"], pockets, wallet, db, "fruit_apple")
	var expected_tomato_val := db.get_sell_price("crop_tomato", "fruit_apple")
	_assert(bool(s_dup.get("ok", false)) and int(s_dup.get("payout", -1)) == expected_tomato_val and wallet.pocket_bells == pre_bells + expected_tomato_val and pockets.count_item("crop_tomato") == 0, "ECON: sell_slots deduplicates & rejects invalid slot indices", s_dup)
	cycles += 1

	# Corrupt save from_dict checks
	shop.from_dict({
		"stage": -3,
		"pending_dropoff_bells": -100,
		"lifetime_volume_bells": -50,
		"daily_limited": [{"id": "furn_chair", "price": -500}, {"id": "", "price": 100}, "garbage"],
	})
	var s_errs := shop.validate_state()
	_assert(not s_errs.is_empty(), "ECON: Corrupt shop save flagged by validate_state()", s_errs)
	_assert(shop.pending_dropoff_bells >= 0 and shop.lifetime_volume_bells >= 0, "ECON: Corrupt negative bells clamped >= 0")
	cycles += 1

	# Drop-off overflow guard
	shop.pending_dropoff_bells = IsleWalletScript.ABD_CAP - 10
	pockets.add_item("crop_tomato", 1)
	var drop_ovf := shop.sell_slots([0], pockets, wallet, db, "fruit_apple", true)
	_assert(not bool(drop_ovf.get("ok", true)) and pockets.count_item("crop_tomato") == 1, "ECON: Drop-off ABD_CAP overflow rejects cleanly without deleting item", drop_ovf)
	cycles += 1

	_assert(direct_arb == 0, "ECON: 0 purchasable direct shop buy<=sell arbitrage items", direct_arb)
	_assert(weed_max_ratio <= 2.5, "ECON: Weed/wildflower cooking profit ratio <= 2.5x (no 16x alchemy!)", "%.2fx" % weed_max_ratio)
	_assert(fake_ing_ok == 0, "ECON: 0 fake/non-edible ingredients accepted", fake_ing_ok)
	_assert(bad_dna_price == 0, "ECON: Malformed pc1| DNA quotes 0 G (no 800 G free money!)", bad_dna_price)
	_assert(gift_leak == 0, "ECON: 0 Harbor gift laundering leaks", gift_leak)

	return {
		"cycles": cycles,
		"direct_arb": direct_arb,
		"weed_max_ratio": weed_max_ratio,
		"fake_ing_ok": fake_ing_ok,
		"bad_dna_price": bad_dna_price,
		"gift_leak": gift_leak,
	}
