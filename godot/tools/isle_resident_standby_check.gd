extends "res://tools/isle_multi_resident_phase3_check.gd"
## Exercises the live authenticated gateway against a disposable three-resident save.

const Habits = preload("res://scripts/isle/agents/isle_personality_quirks.gd")
const Schedules = preload("res://scripts/isle/agents/isle_villager_autonomy.gd")
const GatheringTasks = preload("res://scripts/isle/agents/isle_resource_gathering.gd")


func _check_habits(cid: String) -> void:
	var state := k.get_resident_state(cid)
	var hero := k.get_resident_state("clover")
	var partner := k.get_resident_state("starter_uchi")
	check(state.set_personality_profile(["内向"], ["阅读", "游戏"], "夜猫子").ok, "choose structured traits")
	check(Habits.resolve_temperament(k.villagers, cid) == "dreamy" and Habits.enjoys(state, "read"), "explicit third-resident preferences")
	check(not Habits.is_night(state, 23) and Habits.is_night(state, 7) and not Habits.is_night(state, 8), "night owl crosses midnight")
	partner.set_personality_profile(["外向"], ["音乐"], "早起")
	check(Schedules.get_partner_target_cabin_room(21, k.villagers) == "upstairs" and Schedules.is_partner_sleep_hours(21, k.villagers) and not Schedules.is_partner_sleep_hours(5, k.villagers), "early partner retires at 21 and wakes at 5")
	check(Schedules.get_partner_target_cabin_room(8, k.villagers) == "main", "shop hours preserved")
	var routine := k.hero_life.routine
	hero.set_personality_profile(["规律", "勤快"], ["木工"], "普通")
	routine.seed_for_today(k)
	routine.remember(k, "read")
	check(routine.quiet >= 480 and routine.quiet <= 600 and routine.preference(hero, "chop_tree") > routine.preference(hero, "hit_rock"), "routine pacing and work interest")
	k.pockets.add_item("wood_normal", 9)
	k.pockets.add_item("tool_flimsy_axe", 1)
	check(GatheringTasks.local_need(k, "chop_tree"), "hobby survives sufficient stock")
	hero.set_personality_profile([], [], "普通")
	check(not GatheringTasks.local_need(k, "chop_tree"), "stock guard still applies to ordinary chores")
	check(Habits.resolve_temperament(k.villagers, "starter_uchi") == "lively" and not Habits.enjoys(hero, "read"), "habits are independent")


func _check_limit(cid: String, actor: Dictionary) -> void:
	var rev := int(k.villagers.document(cid).revision)
	var patch := {"revision": rev, "memory": {"op": "add", "text": "记".repeat(97)}}
	check(not submit(actor, "edit_document", patch, "too_long").ok, "97-character note rejected")
	for i in 8:
		patch.memory.text = "约定%d" % i
		patch.revision = rev + i
		check(submit(actor, "edit_document", patch, "fill%d" % i).ok, "memory slot %d" % i)
	patch.revision = rev + 8
	patch.memory.text = "第九条"
	var overflow := submit(actor, "edit_document", patch, "overflow")
	var context: Dictionary = k.resident_gateway._handle_observe(cid).resident_context
	check(not overflow.ok and overflow.reason == "memory_full" and context.memory.size() == 8 and context.memory.has("约定0"), "full memory never silently evicts an earlier note")


func _run() -> void:
	base_dir = OS.get_user_data_dir().path_join("standby_%d" % Time.get_ticks_usec())
	await _setup_active_dual_homestead("standby", base_dir)
	var made := k.create_resident("小葵", _sample_recipe(303), "classic", "home_clover")
	check(made.ok, "third resident")
	var cid := String(made.char_id)
	_check_habits(cid)
	var g := k.resident_gateway
	var credential: Dictionary = g.issue_credential(cid)
	var observer := {"id": 501}
	var auth: Dictionary = g._execute_method(observer, "session.authenticate", {"char_id": cid, "token": credential.token, "acquire_lease": false})
	check(auth.ok and not auth.lease_acquired and not g.is_agent_online(cid), "standby has no lease")
	var before := k.autonomy.get_owner(cid)
	var bio := "## 性格与喜好\n喜欢清晨钓鱼。\n\n## 近况\n"
	var rev := int(k.villagers.document(cid).revision)
	k.villagers.write_document(cid, bio, rev)
	k.villagers.life.record(k, "view", "看湖", {}, [cid])
	k.villagers.life.record(k, "test", "OTHER_PRIVATE_FACT", {}, ["clover"])
	g.push_player_private_chat("clover", "OTHER_PRIVATE_CHAT")
	g.push_player_private_chat(cid, "要不要去看看？")
	var observed: Dictionary = g._execute_method(observer, "self.observe", {})
	var ctx: Dictionary = observed.resident_context
	check(ctx.traits == ["内向"] and ctx.hobbies == ["阅读", "游戏"] and ctx.chronotype == "夜猫子", "Agent sees player-selected habits")
	check(ctx.memory_scope != g._handle_observe("clover").resident_context.memory_scope, "separate resident memory scopes")
	check(ctx.char_id == cid and ctx.document.text == bio and ctx.recent[0].summary == "看湖", "own identity, profile and recent events")
	check(not JSON.stringify(ctx).contains("OTHER_PRIVATE") and ctx.private_chat.size() == 1, "no other resident's private chat or journal")
	check(ctx.unread_private_chat_count == 1 and g.private_chat.get_unread_count(cid, "resident") == 1, "observation does not acknowledge chat")
	check(before == k.autonomy.get_owner(cid) and not g.is_agent_online(cid), "observation leaves local autonomy running")
	check(not g._execute_method(observer, "self.observe", {"char_id": "clover"}).ok, "context cannot cross residents")
	check(not g._execute_method(observer, "action.submit", {"verb": "say"}).ok, "standby cannot write")
	k._notify_player_interaction("starter_uchi", "greet", "clover")
	k._talk_to_npc(cid)
	var page: Dictionary = g._execute_method(observer, "events.read", {"cursor": ctx.cursor})
	check(page.stream_id == ctx.stream_id and page.events.size() == 1 and page.events[0].kind == "player_interaction", "targeted player interaction after snapshot")
	var actor := {"id": 502}
	var acquired: Dictionary = g._execute_method(actor, "session.authenticate", {"char_id": cid, "token": credential.token, "takeover": false})
	check(acquired.ok and k.autonomy.get_owner(cid) == "agent", "explicit takeover")
	g._execute_method(actor, "self.observe", {})
	var pk := k.get_resident_pockets(cid)
	pk.add_item("fruit_apple", 1, -1, "", {"locked": true})
	pk.add_item("fruit_apple", 1)
	k.get_resident_body(cid).fullness = 20
	k.hero_life.elapsed = 30.0
	k.hero_life.advance(k)
	check(pk.count_item("fruit_apple") == 2 and k.get_resident_body(cid).fullness <= 20, "Agent control suspends automatic meals")
	var patch := {"revision": rev + 1, "memory": {"op": "add", "text": "答应周末带小满去湖边。"}}
	var wrote := submit(actor, "edit_document", patch, "note1")
	check(wrote.ok and k.villagers.document(cid).text.begins_with(bio), "write one portable note without rewriting persona", wrote)
	var stale := submit(actor, "edit_document", patch, "note2")
	check(not stale.ok and stale.reason == "document_changed", "stale note cannot replace newer revision", stale)
	patch.revision = rev + 2
	check(submit(actor, "edit_document", patch, "note3").ok and k.villagers.document(cid).revision == rev + 2, "duplicate note is idempotent")
	patch.memory.text = "x\n## 近况"
	check(not submit(actor, "edit_document", patch, "note4").ok, "reject heading injection")
	var released: Dictionary = g._execute_method(actor, "session.release", {"lease_id": actor.lease_id})
	check(released.ok and k.autonomy.get_owner(cid) == "autonomy", "release restores autonomy")
	k.hero_life.elapsed = 30.0
	k.hero_life.advance(k)
	check(k.get_resident_pockets(cid).count_item("fruit_apple") == 1 and k.get_resident_body(cid).fullness > 36 and k.villagers.life.recent(cid, 1)[0].kind == "eat", "autonomy resumes with a real meal and factual journal entry")
	check(k.get_resident_pockets(cid).slots.any(func(item): return item.get("meta", {}).get("locked", false)), "locked food remains")
	k.home.fridge_items.append({"id": "fruit_apple", "qty": 1, "durability": -1, "variant": "", "meta": {"locked": true}})
	k.home.fridge_items.append({"id": "fruit_pear", "qty": 1, "durability": -1, "variant": "", "meta": {}})
	k.get_resident_body(cid).fullness = 20
	k.hero_life.elapsed = 30
	k.hero_life.advance(k)
	check(k.get_resident_body(cid).fullness > 36 and k.home.fridge_items.size() == 1 and k.home.fridge_items[0].meta.get("locked", false), "hungry resident shares the unlocked fridge fruit once")
	check(k.get_resident_pockets(cid).count_item("fruit_pear") == 0, "fridge transfer leaves no duplicate fruit")
	var seen: Dictionary = g._execute_method(observer, "self.observe", {})
	check(seen.resident_context.memory == ["答应周末带小满去湖边。"], "second client sees only committed notes")
	await _close_k()
	var boot := _open_p3("standby", base_dir)
	check(boot.ok, "reopen saved world")
	var restored: Dictionary = k.resident_gateway._handle_observe(cid).resident_context
	check(restored.memory == seen.resident_context.memory and restored.memory_scope == ctx.memory_scope, "same scope and notes after restart")
	k._open_profiles()
	k.ui_root.dialogue.close_dialogue(cid)
	var editor: Variant = k.ui_root.profile_editor
	check(editor.is_open and editor._bound_cid == cid and editor.editor.text.contains("答应周末带小满去湖边。"), "third resident's memory is visible in the player profile editor")
	editor.close_immediate()
	k.ui_root._sync_hud_modal_flags()
	var reopened := login(cid, 504)
	k.resident_gateway._execute_method(reopened, "self.observe", {})
	var edit := {"op": "replace", "old_text": "答应周末带小满去湖边。", "text": "周末已一起去过湖边。"}
	check(submit(reopened, "edit_document", {"revision": rev + 2, "memory": edit}, "note5").ok, "replace exact own memory")
	var remove := {"op": "remove", "old_text": edit.text}
	check(submit(reopened, "edit_document", {"revision": rev + 3, "memory": remove}, "note6").ok, "remove exact own memory")
	check(k.resident_gateway._handle_observe(cid).resident_context.memory.is_empty(), "removed note absent")
	_check_limit(cid, reopened)
	await _close_k()
	await _setup_active_dual_homestead("standby_other", base_dir)
	var other := k.create_resident("小葵", _sample_recipe(303), "classic", "home_clover")
	var other_ctx: Dictionary = k.resident_gateway._handle_observe(other.char_id).resident_context
	check(other.char_id == cid and other_ctx.memory_scope != ctx.memory_scope and other_ctx.memory.is_empty(), "same character ID in a different slot has a distinct memory scope")
	await _close_k()
	print("[SUMMARY] resident_standby passed=%d failed=%d" % [passed, failed])
	quit(1 if failed else 0)
