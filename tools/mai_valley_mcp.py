#!/usr/bin/env python3
"""MaiValley resident MCP server. stdio only, supports single bound resident or `both`."""
from __future__ import annotations

from collections import deque
import json
import os
import re
import socket
import sys
import threading
import time
import uuid
from pathlib import Path

from mai_valley_resident_sdk import (
    MEMORY_OPS,
    MaiValleyResidentClient,
    MaiValleyResidentError,
    _as_nonneg_int,
    extract_context_cursor_state,
)

LEASE_TTL_MS = 60000
COMPANION_LEASE_TTL_MS = 15000
DEFAULT_RPC_TIMEOUT_S = 12.0
MAX_RETAINED_NOTIFICATIONS = 24
RETAINED_NOTIFICATION_PREFIXES = ("tabletop_", "table_", "harbor_")
RESIDENT_ID_RE = re.compile(r"^[a-z0-9_-]{1,64}$")
SHARED_VERBS = (
    "edit_document", "talk", "gift", "create_ugc_item", "react", "post_letter",
    "social_cue", "sketch_studio", "curate_space", "tabletop", "decorate",
    "set_light", "store_item",
    "pickup", "buy_display", "sell_pocket",
    "chop_tree", "hit_rock", "craft_diy",
    "wear", "wear_design", "clear_design",
    "eat_meal", "set_rest", "cast_line",
    "enter_water", "exit_water", "dive",
    "home_invite", "home_respond", "move_home",
    "enter_home", "leave_home", "go_room", "sit", "read_book",
    "renovation",
)
HERO = (
    "start_activity", "finish_activity", "cancel_activity", "walk",
    "tend", "share_meal",
    "place_partner_cabin", "manage_pocket", "claim_mail",
    "preview_renovation", "propose_renovation", "contribute_renovation",
)
MANAGER = (
    "order_display", "arrange_display", "walk", "water_flower",
    "water_crop", "shake_tree", "place_item", "manage_pocket", "gift_player",
    "celebrate_event", "say",
)
RESIDENT_VERBS = (
    "walk", "water_flower", "water_crop", "shake_tree",
    "manage_pocket", "gift_player", "celebrate_event", "say",
)
VERB_SCHEMAS = {
    "tend": {
        "role": "hero",
        "target_kinds": ["crop", "flower", "habitat", "gyroid"],
        "ops": ["water", "feed", "clean", "tune"],
        "pitch_semi": [-5, -3, 0, 2, 4, 7],
        "pattern_idx_range": [0, 3],
        "fields": ["pid", "task", "target_kind", "op", "target_uid", "pattern_idx", "pitch_semi", "muted", "room"],
    },
    "share_meal": {
        "role": "hero",
        "ops": ["serve", "eat", "invite"],
        "required": ["op", "room", "slot_or_uid"],
        "fields": ["op", "room", "slot_or_uid", "x2", "z2", "rot", "picnic_pid", "dish_index"],
    },
    "social_cue": {
        "role": "shared",
        "ops": ["show", "invite", "respond", "frame_photo"],
        "required": ["op"],
        "fields": ["op", "ref_uid", "accept", "note", "wall_mount"],
        "role_by_op": {"frame_photo": "hero", "respond": "manager"},
    },
    "sketch_studio": {
        "role": "shared",
        "ops": ["inspect", "comment", "revise", "craft"],
        "required": ["op", "sketch_id"],
        "fields": ["op", "sketch_id", "expected_rev", "note", "delta"],
        "role_by_op": {"craft": "hero"},
    },
    "curate_space": {
        "role": "shared",
        "ops": ["curate_exhibit", "admire_exhibit", "propose_room_layout", "propose_yard_layout", "advise_renovation", "set_cabin_theme"],
        "required": ["op", "payload"],
        "fields": ["op", "payload"],
        "role_by_op": {
            "set_cabin_theme": "manager",
            "advise_renovation": "manager",
            "propose_room_layout": "hero",
            "propose_yard_layout": "hero_or_manager",
            "curate_exhibit": "shared",
            "admire_exhibit": "shared",
        },
    },
    "home_invite": {
        "role": "shared",
        "required": ["target"],
        "fields": ["target", "home_id"],
    },
    "home_respond": {
        "role": "shared",
        "required": ["invite_id", "accept"],
        "fields": ["invite_id", "accept"],
    },
    "move_home": {
        "role": "shared",
        "required": ["home_id"],
        "fields": ["home_id"],
    },
    "enter_home": {
        "role": "shared",
        "fields": ["home_id", "room_id"],
    },
    "leave_home": {
        "role": "shared",
        "fields": [],
    },
    "go_room": {
        "role": "shared",
        "required": ["room_id"],
        "fields": ["room_id"],
    },
    "sit": {
        "role": "shared",
        "fields": ["uid", "slot"],
    },
    "read_book": {
        "role": "shared",
        "fields": ["bookshelf_uid", "seat_uid"],
    },
    "renovation": {
        "role": "shared",
        "ops": [
            "observe_renovation",
            "preview_renovation",
            "propose_renovation",
            "deposit_funds",
            "deposit_materials",
            "commission_procurement",
            "revise_project",
            "cancel_project",
            "start_construction",
        ],
        "required": ["op"],
        "fields": [
            "op",
            "home_id",
            "blueprint",
            "title",
            "note",
            "draft_id",
            "preferred_origin",
            "style_family",
            "locks",
            "seed",
            "count",
            "bells",
            "coins",
            "amount",
            "item_id",
            "qty",
            "expected_quote_hash",
            "use_loan",
            "move_yard",
        ],
    },
    "tabletop": {
        "role": "shared",
        "ops": [
            "list_boxes",
            "inspect_box",
            "create_box",
            "update_box",
            "copy_box",
            "remix_box",
            "simulate_playtest",
            "list_tables",
            "open_table",
            "invite",
            "respond_invite",
            "join_table",
            "start_match",
            "leave_table",
            "observe_table",
            "act",
        ],
        "required": ["op"],
        "fields": [
            "op",
            "box_id",
            "new_box_id",
            "parent_box_id",
            "box",
            "patch",
            "blobs",
            "license",
            "give_carryable_item",
            "game_id",
            "play_mode",
            "venue",
            "table_id",
            "target_id",
            "target_name",
            "invite_id",
            "accept",
            "role",
            "seats",
            "auto_start",
            "rng_seed",
            "max_seats",
            "num_players",
            "max_turns",
            "runs",
            "req_id",
            "expected_rev",
            "control_gen",
            "action",
            "include_sketches",
        ],
    },
}
STRING = {"type": "string", "minLength": 1}
RESIDENT_ENUM = {"type": "string", "enum": ["clover", "starter_uchi"]}


def tool(name, description, properties=None, required=()):
    return {"name": name, "description": description, "inputSchema": {
        "type": "object", "properties": properties or {}, "additionalProperties": False,
        "required": list(required),
    }}


def is_valid_resident_id(cid: str) -> bool:
    return isinstance(cid, str) and bool(RESIDENT_ID_RE.match(cid))


def _verbs_for(cid: str) -> tuple[str, ...]:
    if cid == "both":
        seen = []
        for v in SHARED_VERBS + HERO + MANAGER:
            if v not in seen:
                seen.append(v)
        return tuple(seen)
    if cid == "clover":
        return SHARED_VERBS + HERO
    if cid == "starter_uchi":
        return SHARED_VERBS + MANAGER
    # Created N-resident (`role == "resident"`, e.g. res_000001): full shared indoor/outdoor everyday verbs (no hero/shop-manager ops).
    seen_r = []
    for v in SHARED_VERBS + RESIDENT_VERBS:
        if v not in seen_r:
            seen_r.append(v)
    return tuple(seen_r)


def tools_for(cid: str):
    verbs = _verbs_for(cid)
    opt_res = {"resident": RESIDENT_ENUM} if cid == "both" else {}
    hero_desc = (
        "start_activity {kind: read/sit/rest/sleep/view/stroll/shop/decorate/cafe, uid?: 家具编号或any, room?: main前厅收银台/left家具厅/clothes服装间/right工具种子间/upstairs搭档二楼, order?: dine_in/takeout, brew_id?: cafe_blend_tide/cafe_oat_latte/cafe_citrus_brew/cafe_cane_mocha, cool_choice?: hot/cool, action_id?: 替换活动或换房时传当前编号}。在海港时 kind:cafe 进入潮音咖啡馆并可点单落座，kind:stroll 走出咖啡馆；买完直接传当前 action_id 和 kind:decorate，角色会自己出店回家。"
        "finish_activity 自然收尾，cancel_activity 立即停止，均需 {action_id}。"
        "walk 用 {destination: shore/fishing_spot/manager/home/shop/partner_cabin/plaza/dock/harbor_cafe/harbor_port_arch/harbor_hill_pavilion/harbor_grand_lighthouse/outdoors}、{pid} 或 {cx,cz}。"
        "若 cabin_pending 为真，用 place_partner_cabin {prefer_plaza?:true, cx?, cz?} 安放搭档小屋。"
        "找不到鱼影时先到岸边。步行和 cast_line {cx,cz} 返回 action_id，用 wait_action 等结果。摘果、农务、拾取用 tend {pid}；取木和采矿先 walk {pid}，到达后 tend {pid,task}；生态缸照料与陶俑调音用 tend {target_kind:crop/flower/habitat/gyroid, op:water/feed/clean/tune, target_uid, pattern_idx?:0..3, pitch_semi?:-5/-3/0/2/4/7, muted?:bool}。"
        "共餐仪式用 share_meal {op:serve/eat/invite, room, slot_or_uid}（遵守餐桌占用锁、W0-5 先进先出新鲜度与搭档作息）。"
        "eat_meal / sell_pocket {slot,item} 传观察原值（跳过 locked 或变质食物）；manage_pocket {op:lock/split/move/sort, slot?, to_slot?, qty?} 管理口袋（unlock 仅玩家手动）；"
        "在家中可用 store_item {mode:deposit/withdraw/fridge_deposit/fridge_withdraw, slot, qty?} 存取家庭仓库或冰箱；工作台/炉灶旁可用 craft_diy {recipe_id, qty?} 按配方/私房谱制作，或在炉灶旁直接传 {method:stew/sear/bake/chill/brew, ingredients:{item_id:qty}, glaze?:cream/terra/celadon/iron, seed?:0..3, dish_name?, save_recipe?:bool} 自由组合口袋与冰箱食材自创料理；claim_mail {mail_id?} 领取信箱包裹。"
        "wear {slot,item} 穿上背包衣物，或 {part,garment_id,dye} 换装；wear_design {design_id,garment_id?,slot?} / clear_design {slot} 穿脱自制图案。"
        "decorate {room,kind:place,source:pocket/storage,slot,item,x2,z2,rot}，move 改传 uid 和坐标角度，stow 只需 room,kind,uid。"
        "住宅改建：preview_renovation 只读预览报价；propose_renovation 提交草案；contribute_renovation {bells?/coins?,item_id?,qty?} 筹备期投入。"
    )
    mgr_desc = (
        "order_display {item_id,quantity} 预订次日晨船补货，arrange_display {department,slot,expected_uid,stock_id} 调整店内陈列；"
        "户外生活：walk {cx,cz} 可达格步行，cast_line {cx,cz} 真实抛竿垂钓，water_flower / water_crop {cx?,cz?} 浇花浇菜，shake_tree {cx?,cz?} 摇树（每棵每日上限3次），"
        "place_item {item_id,cx,cz,rot?} 仅限本人庭院，gift_player {item_id,note?} 送礼给主角，celebrate_event {style?} 节庆欢呼。"
    )
    resident_desc = (
        "居民日常：walk {cx,cz} / {destination} / {pid} 步行，pickup {cx,cz} 或 {pid} 拾取地面物品，"
        "buy_display {item_id,stock_id} / sell_pocket {slot,item} 在搭档小屋买卖，"
        "manage_pocket {op:lock/split/move/sort, slot?, to_slot?, qty?} 管理自己的口袋，"
        "cast_line {cx,cz} 真实抛竿垂钓，water_flower / water_crop {cx?,cz?} 浇花浇菜，shake_tree {cx?,cz?} 摇树，"
        "say {text} 发言，celebrate_event {style?} 节庆欢呼，gift {item_id,target?,note?} 或 gift_player {item_id,note?} 送礼。"
    )
    yard_desc = (
        "本人庭院 decorate {room:yard:hero/yard:partner,kind:place/move/stow/plant,source?:pocket/storage,slot?,item?,uid?,cx?,cz?,rot?,host_pid?,surface_slot?}，搭档室内限 upstairs (x2,z2)。"
        "observe.isle.yards 查看范围与锁；propose_yard_layout 的 payload={ops:[1..24 条 place/move],note?}，待玩家采纳。"
    )
    shared_desc = (
        "pickup {cx,cz} 或 {pid} 拾取脚边地面物品进自己口袋；chop_tree / hit_rock {pid} 或 {cx,cz} 砍木头/敲岩石；"
        "craft_diy {recipe_id, qty?} 在工作台/炉灶旁按谱制作，或在炉灶旁传 {method:stew/sear/bake/chill/brew, ingredients:{item_id:qty}, glaze?, seed?, dish_name?, save_recipe?} 自由组合食材自创料理（自动联动本人冰箱）；"
        "wear {slot,item} 或 {part,garment_id,dye} 换装，wear_design {design_id,garment_id?,slot?} / clear_design {slot} 穿脱自制图案；"
        "eat_meal {slot,item} 进食，set_rest {mode:sleep/rest/awake} 休息与起床；"
        "cast_line {cx,cz} 真实抛竿垂钓；enter_water / exit_water {cx?,cz?} 与 dive {} 穿潜水服下海游泳和潜捕；"
        "buy_display {item_id,stock_id} / sell_pocket {slot,item} 使用自己的钱包与口袋在搭档小屋买卖；"
        "gift {item_id, target?, note?} 将自己口袋中未锁定的物品送给指定居民（多位居民时建议传 target）；"
        "create_ugc_item {name,place,fp,tags,blueprint,dry_run?} 程序化创造 3D 家具（每日配额3件）；"
        "tabletop {op:list_boxes/inspect_box/create_box/update_box/copy_box/remix_box/simulate_playtest/list_tables/open_table/invite/respond_invite/join_table/start_match/leave_table/observe_table/act, ...} "
        "UGC 桌游全链路自治（居民共享）：创作/试玩/授权（list_boxes/inspect_box/create_box/update_box 仅原作者/copy_box/remix_box 强制继承 allow_remix 与署名链/simulate_playtest 沙箱试玩不改原作）、"
        "社交开桌与围观（list_tables/open_table 自动适配家园或海港咖啡馆口袋，绝不自动出海/invite/respond_invite/join_table 支持 role:seat|spectator/start_match/leave_table）、"
        "同源视角游玩（observe_table 返回说明书、私有手牌、实时骰子概率与 legal_actions；act 强制传 table_id、req_id、expected_rev、control_gen 与 action）；"
        "social_cue {op:show/invite/respond/frame_photo, ref_uid?, accept?, note?, wall_mount?}（show/invite/respond 纯运行时零存档；respond 仅搭档；frame_photo 仅主角装裱 0G 纪念相框）；"
        "sketch_studio {op:inspect/comment/revise/craft, sketch_id, expected_rev?, note?, delta?}（inspect 只读物理遥测；comment/revise 带 rev 乐观锁；craft 仅主角且需在工作台旁并消耗真实材料）；"
        "curate_space {op:curate_exhibit/admire_exhibit/propose_room_layout/propose_yard_layout/advise_renovation/set_cabin_theme, payload}（set_cabin_theme/advise_renovation 仅搭档；propose_room_layout 仅主角；propose_yard_layout 仅主角/搭档；展台仅写入 ugc_registry.exhibition）；"
        "react {reaction} 气泡表情，post_letter {body,title?} 投递信件；"
        "合住与搬家：home_invite {target, home_id?} 邀请合住，home_respond {invite_id, accept} 由被邀请人亲自回应，move_home {home_id} 迁居；"
        "多屋室内生活：enter_home {home_id?, room_id?} 进门入室，leave_home {} 出门，go_room {room_id} 换房，sit {uid?, slot?} 落座，read_book {bookshelf_uid?, seat_uid?} 取书阅读，"
        "在自己住所室内可用 set_light {room, uid?, on} 开关灯、store_item {mode:deposit/withdraw/fridge_deposit/fridge_withdraw, slot, qty?, home_id?} 存取仓储/冰箱、decorate {room, kind:place/move/stow, ...} 布置房间；"
        "住宅改建共资：renovation {op:observe_renovation/preview_renovation/propose_renovation/deposit_funds/deposit_materials/commission_procurement/revise_project/cancel_project/start_construction, home_id?, ...} 支持任意居民用本人钱包自愿合资；"
        "当 can_talk 为真，talk {text, target?} 和身边的常住居民当面说话（最多100字，附近多人时传 target）；"
        "edit_document 支持全文更新 {text, revision} 或结构化便携长期记忆 {revision, memory: {op: add|replace|remove, text?, old_text?}}（持久化在居民可见档案「## 长期记忆」小节，最多 8 条、每条 ≤96 字；游戏仅提供角色级便携记忆，不读写各 Agent 私有记忆）。重试同一请求沿用 request_id。"
    )
    if cid == "clover":
        description = hero_desc + yard_desc + shared_desc
    elif cid == "starter_uchi":
        description = mgr_desc + yard_desc + shared_desc
    elif cid == "both":
        description = "【主角 clover】" + hero_desc + "【搭档 starter_uchi】" + mgr_desc + yard_desc + shared_desc
    else:
        description = resident_desc + shared_desc
    result = [
        tool("resident_context", "只读获取居民最新上下文（含身份、memory_scope 分区提示、档案 document、近期经历 recent、便携长期记忆 memory、private_chat、scene、activity、cursor 与 stream_id），不申请租约也不打断自主生活，并锚定游标供 wait_interaction 承接期间互动。", dict(opt_res)),
        tool("wait_interaction", "先交还当前持有的居民租约让其自主生活，再只读等待真实互动或超时（优先 direct_chat、player_interaction、light_touch、邀请、桌游及玩家来源的 companion_moment；不确认未读、不忙轮询、不抢租约、可取消且不阻塞其他工具）。有互动时返回事件与最新上下文。普通超时省略上下文，客户端可继续等待。",
             {"seconds": {"type": "integer", "minimum": 0, "maximum": 300, "default": 30},
              "cursor": {"type": "integer", "minimum": 0, "maximum": 2147483647},
              "stream_id": STRING,
              "kinds": {"type": "array", "items": STRING, "minItems": 1, "maxItems": 32},
              **opt_res}, ()),
        tool("take_control", "显式非抢占接手居民控制权（takeover=false，不抢他人租约，玩家操控时让步返回 preempted_by_player）并刷新最新上下文与控制代次；完成后可调用 release 或 wait_interaction 归还。", dict(opt_res)),
        tool("recall", "只读按关键词检索本人手帐历史（journal.personal），返回最近最多 5 条匹配摘要，不申请租约。",
             {"query": STRING,
              "limit": {"type": "integer", "minimum": 1, "maximum": 5, "default": 5},
              "kind": STRING,
              **opt_res}, ("query",)),
        tool("observe", "连接角色并观察当前生活。isle.bulletin_notes 是过滤后的公告，isle.home_visit 提供串门区域和发言代次；出行只限玩家手动操作。首次观察含离开期间的经历。已有活动可直接接续。", dict(opt_res)),
        tool("look", "按需看一眼角色周围的游戏画面。返回 PNG 和人物、家具编号的像素位置，原点在左上。", dict(opt_res)),
        tool("shop", "查看真实库存、价格、在途商品和管理者可用的陈列位置。", dict(opt_res)),
        tool("act", description,
             {"verb": {"type": "string", "enum": list(verbs)}, "args": {"type": "object"},
              "request_id": STRING, **opt_res}, ("verb", "args")),
        tool("release", "释放控制权。由本地生活继续当前活动。", dict(opt_res)),
    ]
    if cid in ("clover", "both"):
        role_note = "（仅主角 clover 支持）" if cid == "both" else ""
        hero_opt_res = {"resident": {"type": "string", "enum": ["clover"]}} if cid == "both" else {}
        result.append(tool("try_on", f"在服装间按 offers 试穿，返回三视图，不消费。{role_note}",
                           {"item_id": STRING, "stock_id": STRING, **hero_opt_res}, ("item_id", "stock_id")))
    ## R2-U.2 / Phase 3A: wait_action is available for ALL non-hero residents (starter_uchi, res_*, ...)
    ## tracking their unified mover walk execution & terminal outcome (`done` / `cancelled` / `aborted` / `replaced`).
    if cid == "clover":
        result.append(tool("wait_action", "等到活动结束或进入指定阶段。超时返回当前进度，活动继续。",
                           {"action_id": STRING, "phase": STRING,
                            "seconds": {"type": "integer", "minimum": 0, "maximum": 60, "default": 15}},
                           ("action_id",)))
    elif cid == "both":
        result.append(tool("wait_action", "等到活动结束或进入指定阶段（仅主角 clover 支持 hero_life 阶段；搭档按行走执行结算）。超时返回当前进度，活动继续。",
                           {"action_id": STRING, "phase": STRING,
                            "seconds": {"type": "integer", "minimum": 0, "maximum": 60, "default": 15},
                            ## R3-08 / R3-14: only meaningful for `starter_uchi` (pins the waited execution).
                            "execution_id": {"type": "integer", "minimum": 0, "maximum": 2147483647},
                            "resident": {"type": "string", "enum": ["clover", "starter_uchi"]}},
                           ()))
    else:
        result.append(tool("wait_action", "等到角色的行走执行结束（done / cancelled / aborted / replaced）。超时返回当前进度，行走继续。",
                           {"seconds": {"type": "integer", "minimum": 0, "maximum": 60, "default": 15},
                            ## R3-08 / R3-14: an optional PINNED execution id (wait for THAT execution).
                            "execution_id": {"type": "integer", "minimum": 0, "maximum": 2147483647}}, ()))
    return {t["name"]: t for t in result}


def error(reason, **extra):
    return {"ok": False, "reason": reason, **extra}


def _submit_with_control_gen(client, verb: str, args, request: str):
    """Submit an action, transparently obtaining a fresh ownership generation when the gateway
    demands a re-observe (post player-handoff `require_observe`).

    R2-L: an EXPLICITLY stale generation is NEVER silently rewritten / replayed under a newer
    generation. When the client already carried a cached generation (or the caller passed one),
    the `stale_control_gen` response is returned verbatim so the Agent must observe and make a
    fresh decision. Only a client that has NOT yet observed (fresh short-lived companion lease,
    no cached generation) may retry ONCE, and only for `require_observe == True`.

    A rejected submit is never receipt-recorded server side, so retrying the SAME request_id
    after a clean observation is safe and cannot double-execute.
    """
    had_cached_gen = hasattr(client, "scoped_control_gen") and client.scoped_control_gen() is not None
    res = client.action_submit(verb, args, request_id=request)
    if not isinstance(res, dict) or res.get("ok") or res.get("reason") != "stale_control_gen":
        return res
    if had_cached_gen:
        return res
    if not res.get("require_observe"):
        return res
    obs = client.observe()
    if not (isinstance(obs, dict) and obs.get("ok")):
        return res
    # observe() refreshed the scoped generation cache; retry ONCE with the SAME request_id.
    return client.action_submit(verb, args, request_id=request)


def validate_verb_args(cid: str, verb: str, args: dict):
    """Validate consolidated singleplayer verb schemas and strict role fences before dispatch."""
    if not isinstance(args, dict):
        return error("invalid_params")
    if verb == "edit_document" and "memory" in args and args["memory"] is not None:
        if "text" in args:
            return error("invalid_params")
        mem = args["memory"]
        if not isinstance(mem, dict):
            return error("invalid_params")
        rev = args.get("revision")
        if type(rev) is not int or rev < 0:
            return error("invalid_params")
        mem_op = mem.get("op")
        if not isinstance(mem_op, str) or mem_op not in MEMORY_OPS:
            return error("invalid_params")
        if mem_op == "add":
            if not isinstance(mem.get("text"), str) or not mem["text"].strip():
                return error("invalid_params")
        elif mem_op == "replace":
            if not isinstance(mem.get("old_text"), str) or not mem["old_text"].strip():
                return error("invalid_params")
            if not isinstance(mem.get("text"), str) or not mem["text"].strip():
                return error("invalid_params")
        elif mem_op == "remove":
            if not isinstance(mem.get("old_text"), str) or not mem["old_text"].strip():
                return error("invalid_params")
        return None
    schema = VERB_SCHEMAS.get(verb)
    if schema is None:
        return None
    role = schema.get("role")
    if role == "hero" and cid != "clover":
        return error("wrong_role")
    if role == "manager" and cid != "starter_uchi":
        return error("wrong_role")

    if verb == "tend":
        if "target_kind" not in args and "op" not in args and "target_uid" not in args:
            return None
        tk = args.get("target_kind")
        op = args.get("op")
        tuid = args.get("target_uid")
        if not isinstance(tk, str) or tk not in schema["target_kinds"]:
            return error("invalid_params")
        if not isinstance(op, str) or op not in schema["ops"]:
            return error("invalid_params")
        if not isinstance(tuid, str) or not tuid.strip():
            return error("invalid_params")
        if (tk in ("crop", "flower") and op != "water") or (
            tk == "habitat" and op not in ("feed", "clean")
        ) or (tk == "gyroid" and op != "tune"):
            return error("invalid_tend_op")
        if tk == "gyroid":
            if "pattern_idx" in args and args["pattern_idx"] is not None:
                pv = args["pattern_idx"]
                if type(pv) is not int or not (0 <= pv <= 3):
                    return error("invalid_pattern_idx")
            if "pitch_semi" in args and args["pitch_semi"] is not None:
                sv = args["pitch_semi"]
                if type(sv) is not int or sv not in schema["pitch_semi"]:
                    return error("invalid_pitch_semi")
            if "muted" in args and args["muted"] is not None and type(args["muted"]) is not bool:
                return error("invalid_muted")
        return None

    if verb == "home_invite":
        if not isinstance(args.get("target"), str) or not args["target"].strip():
            return error("invalid_params")
        if "home_id" in args and args["home_id"] is not None and not isinstance(args["home_id"], str):
            return error("invalid_params")
        return None

    if verb == "home_respond":
        if not isinstance(args.get("invite_id"), str) or not args["invite_id"].strip():
            return error("invalid_params")
        if type(args.get("accept")) is not bool:
            return error("invalid_params")
        return None

    if verb == "move_home":
        if not isinstance(args.get("home_id"), str) or not args["home_id"].strip():
            return error("invalid_params")
        return None

    if verb == "enter_home":
        if "home_id" in args and args["home_id"] is not None and not isinstance(args["home_id"], str):
            return error("invalid_params")
        if "room_id" in args and args["room_id"] is not None and not isinstance(args["room_id"], str):
            return error("invalid_params")
        return None

    if verb == "leave_home":
        return None

    if verb == "go_room":
        if not isinstance(args.get("room_id"), str) or not args["room_id"].strip():
            return error("invalid_params")
        return None

    if verb == "sit":
        if "uid" in args and args["uid"] is not None and not isinstance(args["uid"], str):
            return error("invalid_params")
        if "slot" in args and args["slot"] is not None:
            if type(args["slot"]) is not int or args["slot"] < 0:
                return error("invalid_params")
        return None

    if verb == "read_book":
        if "bookshelf_uid" in args and args["bookshelf_uid"] is not None and not isinstance(args["bookshelf_uid"], str):
            return error("invalid_params")
        if "seat_uid" in args and args["seat_uid"] is not None and not isinstance(args["seat_uid"], str):
            return error("invalid_params")
        return None

    op = args.get("op")
    if not isinstance(op, str) or op not in schema["ops"]:
        return error("invalid_params")
    if verb == "renovation":
        if "home_id" in args and args["home_id"] is not None and not isinstance(args["home_id"], str):
            return error("invalid_params")
        if op == "preview_renovation":
            if "blueprint" in args and args["blueprint"] is not None and not isinstance(args["blueprint"], dict):
                return error("invalid_params")
            if "locks" in args and args["locks"] is not None and not isinstance(args["locks"], dict):
                return error("invalid_params")
            if "seed" in args and args["seed"] is not None and type(args["seed"]) is not int:
                return error("invalid_params")
            if "count" in args and args["count"] is not None and (type(args["count"]) is not int or args["count"] < 1):
                return error("invalid_params")
        elif op in ("propose_renovation", "revise_project"):
            bp_v = args.get("blueprint")
            if not isinstance(bp_v, dict) or not bp_v:
                return error("invalid_params")
            if "move_yard" in args and args["move_yard"] is not None and type(args["move_yard"]) is not bool:
                return error("invalid_params")
        elif op == "deposit_funds":
            raw_amt = args.get("amount", args.get("bells", args.get("coins")))
            if type(raw_amt) is not int or raw_amt <= 0:
                return error("invalid_params")
        elif op in ("deposit_materials", "commission_procurement"):
            iid = args.get("item_id")
            qty = args.get("qty")
            if not isinstance(iid, str) or not iid.strip() or type(qty) is not int or qty <= 0:
                return error("invalid_params")
        elif op == "start_construction":
            if "use_loan" in args and args["use_loan"] is not None and type(args["use_loan"]) is not bool:
                return error("invalid_params")
            if "expected_quote_hash" in args and args["expected_quote_hash"] is not None and not isinstance(args["expected_quote_hash"], str):
                return error("invalid_params")
        return None
    op_role = schema.get("role_by_op", {}).get(op)
    if op_role == "hero" and cid != "clover":
        return error("wrong_role")
    if op_role == "manager" and cid != "starter_uchi":
        return error("wrong_role")
    if op_role == "hero_or_manager" and cid not in ("clover", "starter_uchi"):
        return error("wrong_role")

    if verb == "share_meal":
        if not isinstance(args.get("room"), str):
            return error("invalid_params")
        raw_ref = args.get("slot_or_uid", "")
        if isinstance(raw_ref, bool) or not isinstance(raw_ref, (str, int)):
            return error("invalid_params")
        if op in ("serve", "eat") and not str(raw_ref).strip():
            return error("invalid_params")
        return None

    if verb == "social_cue":
        if op == "respond" and type(args.get("accept")) is not bool:
            return error("invalid_params")
        if op == "frame_photo" and (not isinstance(args.get("ref_uid"), str) or not args["ref_uid"].strip()):
            return error("invalid_photo_ref")
        if "wall_mount" in args and args["wall_mount"] is not None and type(args["wall_mount"]) is not bool:
            return error("invalid_params")
        return None

    if verb == "sketch_studio":
        sk_id = args.get("sketch_id", "")
        if not isinstance(sk_id, str) or (op != "inspect" and not sk_id.strip()):
            return error("invalid_params")
        if "expected_rev" in args and args["expected_rev"] is not None:
            er = args["expected_rev"]
            if type(er) is not int or er < 1:
                return error("invalid_params")
        if "delta" in args and args["delta"] is not None and not isinstance(args["delta"], dict):
            return error("invalid_params")
        return None

    if verb == "curate_space":
        if not isinstance(args.get("payload"), dict):
            return error("invalid_params")
        return None

    if verb == "tabletop":
        if "play_mode" in args and args["play_mode"] is not None:
            if not isinstance(args["play_mode"], str) or args["play_mode"] not in ("free", "rules"):
                return error("invalid_params")
        if "license" in args and args["license"] is not None:
            if not isinstance(args["license"], str) or args["license"] not in ("play_only", "allow_copy", "allow_remix"):
                return error("invalid_params")
        if "role" in args and args["role"] is not None:
            if not isinstance(args["role"], str) or args["role"] not in ("seat", "spectator"):
                return error("invalid_params")
        if op in ("inspect_box", "copy_box", "update_box"):
            if not isinstance(args.get("box_id"), str) or not args["box_id"].strip():
                return error("invalid_params")
        elif op == "create_box":
            if not isinstance(args.get("box"), dict):
                return error("invalid_params")
        elif op == "remix_box":
            pid = args.get("parent_box_id") or args.get("box_id")
            if not isinstance(pid, str) or not pid.strip():
                return error("invalid_params")
        elif op == "respond_invite":
            if not isinstance(args.get("invite_id"), str) or not args["invite_id"].strip():
                return error("invalid_params")
            if type(args.get("accept")) is not bool:
                return error("invalid_params")
        elif op == "join_table":
            if not isinstance(args.get("table_id"), str) or not args["table_id"].strip():
                return error("invalid_params")
        elif op == "act":
            if not isinstance(args.get("table_id"), str) or not args["table_id"].strip():
                return error("missing_table_id")
            if not isinstance(args.get("req_id"), str) or not args["req_id"].strip():
                return error("missing_req_id")
            er = args.get("expected_rev")
            if type(er) is not int or er < 0:
                return error("missing_expected_rev")
            cg = args.get("control_gen")
            if type(cg) is not int or cg < 0:
                return error("missing_control_gen")
            act_d = args.get("action")
            act_op = args.get("action_op")
            if not (isinstance(act_d, dict) and isinstance(act_d.get("op"), str) and act_d["op"].strip()) and not (
                isinstance(act_op, str) and act_op.strip()
            ):
                return error("invalid_params")
        return None

    return None


def _godot_userdata_roots() -> list[Path]:
    home = Path.home()
    roots: list[Path] = []
    xdg_data = os.environ.get("XDG_DATA_HOME", "").strip()
    if xdg_data:
        roots.append(Path(xdg_data) / "godot" / "app_userdata")
    roots.extend(
        [
            home / "Library" / "Application Support" / "Godot" / "app_userdata",
            home / ".local" / "share" / "godot" / "app_userdata",
        ]
    )
    appdata = os.environ.get("APPDATA", "").strip()
    if appdata:
        roots.append(Path(appdata) / "Godot" / "app_userdata")
    return roots


def _discover_godot_fallback_token(cid: str, filenames: tuple[str, ...]) -> str:
    safe_cid = "".join(ch for ch in cid.strip().lower() if ch.isalnum() or ch in ("_", "-"))
    if not safe_cid:
        return ""
    roots = _godot_userdata_roots()
    for tpl in filenames:
        fname = tpl.format(cid=safe_cid)
        best_tok = ""
        best_mtime = -1.0
        for base in roots:
            if not base.is_dir():
                continue
            for p in base.glob(f"*/{fname}"):
                if not p.is_file():
                    continue
                try:
                    tok = p.read_text(encoding="utf-8").strip()
                    if not tok:
                        continue
                    mt = p.stat().st_mtime
                    if mt >= best_mtime:
                        best_mtime = mt
                        best_tok = tok
                except OSError:
                    continue
        if best_tok:
            return best_tok
    return ""


def _resolve_token_for(cid: str, single_mode: bool, companion_mode: bool = False) -> str:
    upper = cid.upper()
    role_file = os.environ.get(f"MAIVALLEY_TOKEN_FILE_{upper}")
    if role_file:
        p = Path(role_file).expanduser()
        if p.is_file():
            return p.read_text(encoding="utf-8").strip()
    role_tok = os.environ.get(f"MAIVALLEY_TOKEN_{upper}", "").strip()
    if role_tok:
        return role_tok
    if single_mode:
        path = os.environ.get("MAIVALLEY_TOKEN_FILE")
        if path:
            p = Path(path).expanduser()
            if p.is_file():
                return p.read_text(encoding="utf-8").strip()
        env_tok = os.environ.get("MAIVALLEY_TOKEN", "").strip()
        if env_tok or not companion_mode:
            return env_tok
    if companion_mode:
        comp_f = Path.home() / ".config" / "maivalley" / f"{cid}.companion.token"
        if comp_f.is_file():
            tok = comp_f.read_text(encoding="utf-8").strip()
            if tok:
                return tok
        default_f = Path.home() / ".config" / "maivalley" / f"{cid}.token"
        if default_f.is_file():
            tok = default_f.read_text(encoding="utf-8").strip()
            if tok:
                return tok
        return _discover_godot_fallback_token(
            cid,
            ("issued_companion_token_{cid}.txt", "issued_token_{cid}.txt"),
        )
    default_f = Path.home() / ".config" / "maivalley" / f"{cid}.token"
    if default_f.is_file():
        return default_f.read_text(encoding="utf-8").strip()
    return ""


def _extract_notification_kind(notif: dict) -> str:
    params = notif.get("params")
    if isinstance(params, dict):
        k = params.get("kind")
        if isinstance(k, str) and k.strip():
            return k.strip().lower()
        ev = params.get("event")
        if isinstance(ev, dict):
            ek = ev.get("kind")
            if isinstance(ek, str) and ek.strip():
                return ek.strip().lower()
    top_k = notif.get("kind")
    if isinstance(top_k, str) and top_k.strip():
        return top_k.strip().lower()
    meth = notif.get("method")
    if isinstance(meth, str) and meth.strip() and meth.strip().lower() != "resident.wake":
        return meth.strip().lower()
    return ""


def _is_retained_notification(notif: dict) -> bool:
    kind = _extract_notification_kind(notif)
    return bool(kind) and kind.startswith(RETAINED_NOTIFICATION_PREFIXES)


class _SingleSlot:
    def __init__(self, cid: str, single_mode: bool, companion_mode: bool = False):
        self.cid = cid
        self.single_mode = single_mode
        self.companion_mode = companion_mode
        self.lock = threading.RLock()
        self.client: MaiValleyResidentClient | None = None
        self.recap = None
        self._retained_notifications: deque[dict] = deque(maxlen=MAX_RETAINED_NOTIFICATIONS)
        self._event_stream_id: str = ""
        self._event_cursor: int | None = None

    def _resolve_port(self) -> int:
        raw_port = os.environ.get("MAIVALLEY_PORT", "").strip()
        if raw_port.isascii() and raw_port.isdigit() and 1 <= int(raw_port) <= 65535:
            return int(raw_port)
        return MaiValleyResidentClient.discover_local_port(19780)

    def _resolve_timeout(self, default_s: float = DEFAULT_RPC_TIMEOUT_S) -> float:
        raw = os.environ.get("MAIVALLEY_TIMEOUT", os.environ.get("MAIVALLEY_RPC_TIMEOUT", "")).strip()
        if raw:
            try:
                val = float(raw)
                if val == val and 1.0 <= val <= 120.0:
                    return val
            except ValueError:
                pass
        return default_s

    def _transport_error(
        self,
        exc: BaseException,
        *,
        port: int | None = None,
        timeout_s: float | None = None,
        include_char_id: bool = True,
        **extra,
    ) -> dict:
        fields: dict = dict(extra)
        if include_char_id:
            fields.setdefault("char_id", self.cid)
        if port is not None:
            fields["port"] = port
        if isinstance(exc, (TimeoutError, socket.timeout)):
            if timeout_s is not None:
                fields["timeout_s"] = round(float(timeout_s), 2)
            fields["hint"] = "游戏网关响应超时；慢设备或网页软件渲染可调大 MAIVALLEY_TIMEOUT（默认 12 秒）后重试。"
            return error("gateway_timeout", **fields)
        if isinstance(exc, ConnectionRefusedError):
            fields["hint"] = "本地网关端口未监听；请确认游戏或 Web 中继已启动，并核对 MAIVALLEY_PORT。"
            return error("connection_refused", **fields)
        if isinstance(exc, (ConnectionResetError, BrokenPipeError)):
            fields["hint"] = "与游戏网关的连接被断开；请确认游戏未关闭后重试。"
            return error("connection_lost", **fields)
        fields["detail"] = type(exc).__name__
        return error("check_game_port_and_token_file", **fields)

    def _client_kind(self) -> str | None:
        return "maibot_companion" if self.companion_mode else None

    def has_active_lease(self) -> bool:
        with self.lock:
            return bool(self.client is not None and self.client.lease_id)

    def _seed_event_cursor(self, stream_id: str, cursor: int | None):
        sid = stream_id.strip() if isinstance(stream_id, str) else ""
        cur = _as_nonneg_int(cursor)
        with self.lock:
            if sid and self._event_stream_id and sid != self._event_stream_id:
                self._event_stream_id = sid
                self._event_cursor = cur
                return
            if sid and not self._event_stream_id:
                self._event_stream_id = sid
            if self._event_cursor is None and cur is not None:
                self._event_cursor = cur

    def _record_event_cursor(self, stream_id: str, cursor: int | None):
        sid = stream_id.strip() if isinstance(stream_id, str) else ""
        cur = _as_nonneg_int(cursor)
        with self.lock:
            if sid and self._event_stream_id and sid != self._event_stream_id:
                self._event_stream_id = sid
                self._event_cursor = cur
                return
            if sid:
                self._event_stream_id = sid
            if cur is not None:
                self._event_cursor = cur

    def _snapshot_event_cursor(self) -> tuple[str, int | None]:
        with self.lock:
            return (self._event_stream_id, self._event_cursor)

    def _open_readonly_client(self, *, timeout: float | None = None) -> tuple[MaiValleyResidentClient | None, dict | None, str]:
        token = _resolve_token_for(self.cid, self.single_mode, self.companion_mode)
        if not token:
            return None, error("missing_token", char_id=self.cid), ""
        port = self._resolve_port()
        eff_timeout = self._resolve_timeout() if timeout is None else float(timeout)
        client = MaiValleyResidentClient(port=port, timeout=eff_timeout)
        try:
            auth = client.authenticate(
                token,
                char_id=self.cid,
                acquire_lease=False,
                client_kind=self._client_kind(),
            )
            if not isinstance(auth, dict) or not auth.get("ok"):
                extra = {
                    k: auth[k]
                    for k in ("holder_kind", "holder_lease_expires_in_ms", "expected_char_id")
                    if isinstance(auth, dict) and k in auth
                }
                client.close()
                return None, error((auth or {}).get("reason", "authentication_failed"), char_id=self.cid, **extra), token
            if client.char_id != self.cid:
                observed = client.char_id
                client.close()
                return None, error("identity_mismatch", char_id=self.cid, observed_char_id=observed), token
            return client, None, token
        except MaiValleyResidentError as exc:
            client.close()
            reason = exc.data.get("reason") if isinstance(exc.data, dict) else None
            return None, error(reason or "gateway_error", char_id=self.cid), token
        except (OSError, TimeoutError, ValueError, OverflowError):
            client.close()
            raise

    def disconnect(self):
        if self.client:
            self._drain_and_retain_notifications()
            self.client.close()
            self.client = None

    def _drain_and_retain_notifications(self):
        with self.lock:
            if not self.client:
                return
            pending = getattr(self.client, "pending_notifications", None)
            if not isinstance(pending, (list, deque)):
                return
            for notif in list(pending):
                if isinstance(notif, dict) and _is_retained_notification(notif):
                    self._retained_notifications.append(dict(notif))
            pending.clear()

    def heartbeat_once(self):
        with self.lock:
            if self.client and self.client.lease_id:
                try:
                    if not self.client.heartbeat(lease_ttl_ms=LEASE_TTL_MS).get("ok"):
                        self.disconnect()
                    else:
                        self._drain_and_retain_notifications()
                except (OSError, MaiValleyResidentError, ValueError):
                    self.disconnect()

    def connect(
        self,
        *,
        acquire_lease: bool = True,
        client_kind: str | None = None,
        lease_ttl_ms: int = LEASE_TTL_MS,
        takeover: bool = False,
    ):
        token = _resolve_token_for(self.cid, self.single_mode, self.companion_mode)
        if not token:
            return error("missing_token", char_id=self.cid)
        port = self._resolve_port()
        client = MaiValleyResidentClient(port=port, timeout=self._resolve_timeout())
        try:
            auth = client.authenticate(
                token,
                char_id=self.cid,
                lease_ttl_ms=lease_ttl_ms if acquire_lease else None,
                takeover=takeover,
                acquire_lease=acquire_lease,
                client_kind=client_kind,
            )
            if not auth.get("ok"):
                extra = {
                    k: auth[k]
                    for k in ("holder_kind", "holder_lease_expires_in_ms")
                    if k in auth
                }
                return error(auth.get("reason", "authentication_failed"), **extra)
            if client.char_id != self.cid:
                return error("identity_mismatch")
            self.recap = auth.get("offline_summary", {}).get("isle_recap")
            self.client = client
        finally:
            if self.client is not client:
                client.close()
        return None

    def release(self, reason: str = "graceful_release"):
        with self.lock:
            try:
                if self.client and self.client.lease_id:
                    return self.client.release(reason=reason)
                return {"ok": True, "released": False}
            except (OSError, MaiValleyResidentError, ValueError):
                return error("connection_lost")
            finally:
                self.disconnect()

    def release_if_leased(self, reason: str = "wait_interaction") -> bool:
        with self.lock:
            if not (self.client and self.client.lease_id):
                return False
            res = self.release(reason=reason)
            return bool(isinstance(res, dict) and (res.get("released", False) or not res.get("ok", True)))

    def resident_context(self) -> dict:
        """Pure read-only resident context query (never acquires/disturbs any lease or blocks waits)."""
        port = self._resolve_port()
        timeout_s = self._resolve_timeout()
        last_exc: BaseException | None = None
        for attempt in range(2):
            ro_client = None
            try:
                ro_client, failure, _ = self._open_readonly_client(timeout=timeout_s)
                if failure:
                    return failure
                assert ro_client is not None
                res = ro_client.resident_context(char_id=self.cid, ensure_cursor=True)
                if isinstance(res, dict) and res.get("ok"):
                    self._seed_event_cursor(
                        str(res.get("stream_id", "") or ""),
                        _as_nonneg_int(res.get("cursor")),
                    )
                    res["read_only"] = True
                    res["has_lease"] = self.has_active_lease()
                return res if isinstance(res, dict) else error("observe_failed", char_id=self.cid)
            except MaiValleyResidentError as exc:
                reason = exc.data.get("reason") if isinstance(exc.data, dict) else None
                return error(reason or "gateway_error", char_id=self.cid)
            except (OSError, TimeoutError, ValueError, OverflowError) as exc:
                last_exc = exc
                if attempt:
                    return self._transport_error(exc, port=port, timeout_s=timeout_s)
            finally:
                if ro_client is not None:
                    ro_client.close()
        return self._transport_error(last_exc or OSError("connect_failed"), port=port, timeout_s=timeout_s)

    def recall(self, args: dict) -> dict:
        """Pure read-only keyword search over this resident's `journal.personal` history (max 5)."""
        raw_q = args.get("query")
        if not isinstance(raw_q, str) or not raw_q.strip():
            return error("invalid_params")
        limit = args.get("limit", 5)
        kind = str(args.get("kind", "") or "").strip()
        port = self._resolve_port()
        timeout_s = self._resolve_timeout()
        last_exc: BaseException | None = None
        for attempt in range(2):
            ro_client = None
            try:
                ro_client, failure, _ = self._open_readonly_client(timeout=timeout_s)
                if failure:
                    return failure
                assert ro_client is not None
                return ro_client.recall(raw_q, limit=limit, kind=kind, char_id=self.cid)
            except MaiValleyResidentError as exc:
                reason = exc.data.get("reason") if isinstance(exc.data, dict) else None
                return error(reason or "gateway_error", char_id=self.cid)
            except (OSError, TimeoutError, ValueError, OverflowError) as exc:
                last_exc = exc
                if attempt:
                    return self._transport_error(exc, port=port, timeout_s=timeout_s)
            finally:
                if ro_client is not None:
                    ro_client.close()
        return self._transport_error(last_exc or OSError("connect_failed"), port=port, timeout_s=timeout_s)

    def _take_control_companion(self) -> dict:
        """Companion-mode take_control: verifies action permission & refreshes context on a short
        non-preemptive lease, then releases immediately so companion mode holds zero standing lease."""
        with self.lock:
            for attempt in range(2):
                self.disconnect()
                try:
                    failure = self.connect(
                        acquire_lease=True,
                        client_kind="maibot_companion",
                        lease_ttl_ms=COMPANION_LEASE_TTL_MS,
                        takeover=False,
                    )
                    if failure:
                        return failure
                    assert self.client is not None
                    ctx_res = self.client.resident_context(char_id=self.cid, ensure_cursor=True)
                    if not isinstance(ctx_res, dict) or not ctx_res.get("ok"):
                        return ctx_res if isinstance(ctx_res, dict) else error("observe_failed", char_id=self.cid)
                    self._seed_event_cursor(
                        str(ctx_res.get("stream_id", "") or ""),
                        _as_nonneg_int(ctx_res.get("cursor")),
                    )
                    control_owner = str(ctx_res.get("control_owner", "") or "")
                    if control_owner == "player":
                        return {
                            "ok": False,
                            "reason": "preempted_by_player",
                            "char_id": self.cid,
                            "has_lease": False,
                            "companion_short_lease": True,
                            "control_owner": "player",
                            "control_gen": ctx_res.get("control_gen"),
                            "world_epoch": ctx_res.get("world_epoch"),
                            "cursor": ctx_res.get("cursor"),
                            "stream_id": ctx_res.get("stream_id", ""),
                            "resident_context": ctx_res.get("resident_context", {}),
                        }
                    return {
                        "ok": True,
                        "char_id": self.cid,
                        "has_lease": False,
                        "companion_short_lease": True,
                        "world_epoch": ctx_res.get("world_epoch"),
                        "control_gen": ctx_res.get("control_gen"),
                        "control_owner": control_owner or "agent",
                        "cursor": ctx_res.get("cursor"),
                        "stream_id": ctx_res.get("stream_id", ""),
                        "resident_context": ctx_res.get("resident_context", {}),
                    }
                except MaiValleyResidentError as exc:
                    reason = exc.data.get("reason") if isinstance(exc.data, dict) else None
                    return error(reason or "gateway_error", char_id=self.cid)
                except (OSError, TimeoutError, ValueError, OverflowError) as exc:
                    if attempt:
                        return self._transport_error(exc, port=self._resolve_port(), timeout_s=self._resolve_timeout())
                finally:
                    if self.client is not None:
                        if self.client.lease_id:
                            try:
                                self.client.release(reason="companion_short_turn_done")
                            except Exception:
                                pass
                        self.disconnect()
        return error("check_game_port_and_token_file", char_id=self.cid)

    def take_control(self) -> dict:
        """Explicitly acquires a non-preemptive resident lease (`takeover=False`) and refreshes context."""
        if self.companion_mode:
            return self._take_control_companion()
        with self.lock:
            for attempt in range(2):
                try:
                    if self.client is not None and self.client.lease_id:
                        hb = self.client.heartbeat(lease_ttl_ms=LEASE_TTL_MS)
                        if not (isinstance(hb, dict) and hb.get("ok")):
                            self.disconnect()
                    if self.client is None or not self.client.lease_id:
                        self.disconnect()
                        failure = self.connect(
                            acquire_lease=True,
                            client_kind=None,
                            lease_ttl_ms=LEASE_TTL_MS,
                            takeover=False,
                        )
                        if failure:
                            return failure
                    assert self.client is not None
                    ctx_res = self.client.resident_context(char_id=self.cid, ensure_cursor=True)
                    if not isinstance(ctx_res, dict) or not ctx_res.get("ok"):
                        self.release(reason="take_control_observe_failed")
                        return ctx_res if isinstance(ctx_res, dict) else error("observe_failed", char_id=self.cid)
                    self._seed_event_cursor(
                        str(ctx_res.get("stream_id", "") or ""),
                        _as_nonneg_int(ctx_res.get("cursor")),
                    )
                    control_owner = str(ctx_res.get("control_owner", "") or "")
                    if control_owner == "player":
                        self.release(reason="preempted_by_player")
                        return {
                            "ok": False,
                            "reason": "preempted_by_player",
                            "char_id": self.cid,
                            "has_lease": False,
                            "control_owner": "player",
                            "control_gen": ctx_res.get("control_gen"),
                            "world_epoch": ctx_res.get("world_epoch"),
                            "cursor": ctx_res.get("cursor"),
                            "stream_id": ctx_res.get("stream_id", ""),
                            "resident_context": ctx_res.get("resident_context", {}),
                        }
                    out = {
                        "ok": True,
                        "char_id": self.cid,
                        "has_lease": bool(self.client.lease_id),
                        "lease_id": self.client.lease_id,
                        "world_epoch": ctx_res.get("world_epoch"),
                        "control_gen": ctx_res.get("control_gen"),
                        "control_owner": control_owner or "agent",
                        "cursor": ctx_res.get("cursor"),
                        "stream_id": ctx_res.get("stream_id", ""),
                        "resident_context": ctx_res.get("resident_context", {}),
                    }
                    if self.recap is not None:
                        out["recap"] = self.recap
                        self.recap = None
                    return out
                except MaiValleyResidentError as exc:
                    self.disconnect()
                    reason = exc.data.get("reason") if isinstance(exc.data, dict) else None
                    return error(reason or "gateway_error", char_id=self.cid)
                except (OSError, TimeoutError, ValueError, OverflowError) as exc:
                    self.disconnect()
                    if attempt:
                        return self._transport_error(exc, port=self._resolve_port(), timeout_s=self._resolve_timeout())
        return error("check_game_port_and_token_file", char_id=self.cid)

    def validate_wait_interaction_args(self, args: dict):
        if not isinstance(args, dict):
            return error("invalid_params")
        if "kinds" in args and args["kinds"] is not None:
            kinds = args["kinds"]
            if not isinstance(kinds, list) or not kinds or any(not isinstance(k, str) or not k.strip() for k in kinds):
                return error("invalid_params")
        if "stream_id" in args and args["stream_id"] is not None:
            if not isinstance(args["stream_id"], str) or not args["stream_id"].strip():
                return error("invalid_params")
        return None

    def wait_interaction_run(
        self,
        args: dict,
        cancel: threading.Event,
        *,
        released_lease: bool,
        start_stream_id: str,
        start_cursor: int | None,
    ) -> dict:
        """Runs on a cancellable background thread with its own read-only socket.

        NEVER holds `self.lock` across polling/sleeping and NEVER acquires a lease.
        """
        ro_client: MaiValleyResidentClient | None = None
        token = ""
        try:
            for attempt in range(2):
                try:
                    ro_client, failure, token = self._open_readonly_client(timeout=self._resolve_timeout())
                    if failure:
                        failure["released_lease"] = released_lease
                        return failure
                    break
                except (OSError, TimeoutError, ValueError, OverflowError) as exc:
                    if attempt or cancel.is_set():
                        if cancel.is_set():
                            return error("cancelled", char_id=self.cid, released_lease=released_lease)
                        return self._transport_error(exc, port=self._resolve_port(), timeout_s=self._resolve_timeout(), released_lease=released_lease)
            assert ro_client is not None
            res = ro_client.wait_interaction(
                timeout_s=float(args.get("seconds", 30)),
                cursor=start_cursor,
                stream_id=start_stream_id if start_stream_id else None,
                kinds=args.get("kinds"),
                release_lease=False,
                token=token,
                char_id=self.cid,
                client_kind=self._client_kind(),
                poll_interval_s=0.5,
                max_poll_interval_s=1.2,
                cancel_event=cancel,
            )
            if not isinstance(res, dict):
                return error("wait_failed", char_id=self.cid, released_lease=released_lease)
            # An uneventful timeout should not re-inject the profile and private messages.
            if res.get("timed_out") and not res.get("stream_changed") and not res.get("cursor_gap"):
                res.pop("resident_context", None)
            res["released_lease"] = released_lease
            res["has_lease"] = self.has_active_lease()
            return res
        except MaiValleyResidentError as exc:
            reason = exc.data.get("reason") if isinstance(exc.data, dict) else None
            return error(reason or "gateway_error", char_id=self.cid, released_lease=released_lease)
        except (OSError, TimeoutError, ValueError, OverflowError):
            if cancel.is_set():
                return error("cancelled", char_id=self.cid, released_lease=released_lease)
            return error("connection_lost", char_id=self.cid, released_lease=released_lease)
        finally:
            if ro_client is not None:
                ro_client.close()

    def _call_companion(self, name: str, args: dict, request: str, target_exec_id: int = -1):
        """Short-lived companion mode: read-only calls NEVER acquire a resident lease;
        action/render calls acquire a bounded lease (<=15s, takeover=False) and release immediately."""
        read_only = name in ("observe", "shop", "wait_action")
        with self.lock:
            sent = False
            for attempt in range(2):
                # Always ensure clean mode match (never reuse a leased socket for read-only or vice-versa)
                self.disconnect()
                try:
                    failure = self.connect(
                        acquire_lease=not read_only,
                        client_kind="maibot_companion",
                        lease_ttl_ms=COMPANION_LEASE_TTL_MS,
                    )
                    if failure:
                        return failure
                    assert self.client is not None
                    if name == "act":
                        sent = True
                        return _submit_with_control_gen(self.client, args["verb"], args["args"], request)
                    if name == "wait_action":
                        return self._wait_action(args, target_exec_id)
                    if name == "try_on":
                        return self.client.try_on(args["item_id"], args["stock_id"])
                    return self.read(name)
                except MaiValleyResidentError as exc:
                    reason = exc.data.get("reason") if isinstance(exc.data, dict) else None
                    return error(reason or "gateway_error", request_id=request)
                except (OSError, TimeoutError, ValueError, OverflowError) as exc:
                    if sent:
                        return error("outcome_unknown", request_id=request)
                    if attempt:
                        return self._transport_error(exc, port=self._resolve_port(), timeout_s=self._resolve_timeout(), include_char_id=False)
                finally:
                    if self.client is not None:
                        if self.client.lease_id:
                            try:
                                self.client.release(reason="companion_short_turn_done")
                            except Exception:
                                pass
                        self.disconnect()

    def validate_wait_action_args(self, args: dict):
        """R3-08: STRICT per-resident `wait_action` argument validation, run BEFORE any worker
        thread is spawned (the worker must never raise `KeyError: 'action_id'`).

        - clover: a non-empty string `action_id` is REQUIRED.
        - starter_uchi: `execution_id` is optional; when present it must be a non-negative int.
        """
        if not isinstance(args, dict):
            return error("invalid_params")
        if self.cid == "clover":
            action_id = args.get("action_id", None)
            if not isinstance(action_id, str) or not action_id.strip():
                return error("invalid_params")
        else:
            if "execution_id" in args and args["execution_id"] is not None:
                eid = args["execution_id"]
                if type(eid) is not int or eid < 0:
                    return error("invalid_params")
        return None

    def _wait_action(self, args: dict, target_exec_id: int = -1):
        """R3-14: ONE non-blocking poll of the unified mover walk execution and its terminal
        outcome (`done` / `cancelled` / `aborted` / `replaced`).

        The wait pins a TARGET execution id (an explicit `args["execution_id"]`, else the live
        `execution_id` of this first poll) and matches a terminal state STRICTLY for that id in
        `recent_outcomes` - so an execution replaced by a newer one returns `replaced` immediately
        instead of waiting for (and reporting) the newer execution's `done`.

        The caller owns the loop (cancellable worker thread): this method never sleeps and never
        holds the slot lock across a wait.
        """
        assert self.client is not None
        if self.cid == "clover":
            return self.client.activity()
        act = self.client.activity()
        if not isinstance(act, dict) or not act.get("ok"):
            return act if isinstance(act, dict) else error("gateway_error")
        cur_eid = 0
        try:
            cur_eid = int(act.get("execution_id", 0) or 0)
        except (TypeError, ValueError):
            cur_eid = 0
        pinned = int(target_exec_id) if int(target_exec_id) >= 0 else -1
        if pinned < 0:
            raw_eid = args.get("execution_id", None)
            if type(raw_eid) is int and raw_eid >= 0:
                pinned = raw_eid
            else:
                pinned = cur_eid
        outcome = None
        for oc in act.get("recent_outcomes", []) or []:
            if not isinstance(oc, dict):
                continue
            try:
                oc_eid = int(oc.get("execution_id", 0) or 0)
            except (TypeError, ValueError):
                continue
            if oc_eid == pinned:
                outcome = oc
                break
        if outcome is not None:
            state = str(outcome.get("state", ""))
        elif pinned <= 0:
            state = str(act.get("walk_state", "idle"))
        elif cur_eid != pinned:
            ## R4-11: NEVER fabricate `replaced` when `pinned` is neither active nor in
            ## `recent_outcomes` (unknown, never-issued, cross-session, or evicted execution id).
            return {
                "ok": False,
                "reason": "unknown_execution",
                "walk_state": "unknown_execution",
                "execution_id": pinned,
                "target_execution_id": pinned,
                "current_execution_id": cur_eid,
                "recent_outcomes": act.get("recent_outcomes", []),
                "terminal": False,
                "timed_out": False,
            }
        else:
            state = str(act.get("walk_state", "") or "running")
        terminal = state in ("done", "cancelled", "aborted", "replaced") or (pinned <= 0 and not act.get("active"))
        return {
            "ok": True,
            "activity": act.get("activity", {}),
            "walk_state": state or str(act.get("walk_state", "idle")),
            "execution_id": pinned if pinned > 0 else cur_eid,
            "target_execution_id": pinned,
            "destination_cell": act.get("destination_cell", []),
            "recent_outcomes": act.get("recent_outcomes", []),
            "terminal": terminal,
            "timed_out": False,
        }

    def read(self, name: str):
        assert self.client is not None
        if name == "look":
            return self.client.look()
        obs = self.client.observe()
        if isinstance(obs, dict):
            obs_sid, obs_cur = extract_context_cursor_state(obs)
            if obs_cur is not None or obs_sid:
                self._seed_event_cursor(obs_sid, obs_cur)
        world = obs.get("isle", {})
        if "scene" not in world:
            return error("isle_not_ready")
        if name == "shop":
            return {"ok": True, **{k: world[k] for k in ("displays", "prices", "inbound", "catalog", "shop", "names", "sales_rooms") if k in world}}
        view = {"ok": True, "char_id": self.cid, **world["scene"]}
        for key in (
            "name", "role", "home_id", "homes", "region", "cabin_pending", "tent_pending", "in_cabin", "cell",
            "inventory", "ugc_remaining_today", "ugc_crafted", "known_recipes", "custom_recipes",
            "cooking_unlocked", "mailbox", "unwatered_flowers_count", "unwatered_crops_count",
            "nearest_unwatered_flora", "document", "wallet", "body", "targets", "fishing_spots",
            "fishing_state", "swimming", "renovation", "environment", "exhibition", "sketches",
            "life_marks", "active_event", "day_key", "visitors_today", "starry_night", "player_away",
            "tabletop",
            ## R2-U.2: ownership generation / owner and the partner's mover walk must be visible.
            "control_gen", "control_owner", "moving", "execution_id", "walk_activity",
            "walk_state", "recent_outcomes",
        ):
            if key in world and key not in view:
                view[key] = world[key]
        with self.lock:
            self._drain_and_retain_notifications()
            retained = list(self._retained_notifications)
            self._retained_notifications.clear()
        view["notifications"] = retained
        if self.recap is not None:
            view["recap"] = self.recap
            self.recap = None
        journal_raw = world.get("journal")
        if isinstance(journal_raw, list):
            view["recent"] = [
                {k: f.get(k) for k in ("id", "stamp", "kind", "summary")}
                for f in journal_raw[:5]
                if isinstance(f, dict)
            ]
        else:
            view["recent"] = []
        return view

    def call(self, name: str, args: dict, target_exec_id: int = -1):
        if name == "release":
            return self.release()
        if name == "resident_context":
            return self.resident_context()
        if name == "recall":
            return self.recall(args)
        if name == "take_control":
            return self.take_control()
        if name == "try_on" and self.cid != "clover":
            return error("wrong_role")
        if name == "act":
            if args.get("verb") not in _verbs_for(self.cid):
                return error("wrong_role")
            v_err = validate_verb_args(self.cid, args["verb"], args["args"])
            if v_err is not None:
                return v_err
        request = args.get("request_id") or uuid.uuid4().hex
        if self.companion_mode:
            return self._call_companion(name, args, request, target_exec_id)
        with self.lock:
            # A lost acknowledgement may hide a completed purchase. Never retry a write here.
            sent = False
            for attempt in range(2):
                try:
                    if self.client is None:
                        failure = self.connect()
                        if failure:
                            return failure
                    assert self.client is not None
                    if name == "act":
                        sent = True
                        return _submit_with_control_gen(self.client, args["verb"], args["args"], request)
                    if name == "wait_action":
                        return self._wait_action(args, target_exec_id)
                    if name == "try_on":
                        return self.client.try_on(args["item_id"], args["stock_id"])
                    return self.read(name)
                except MaiValleyResidentError as exc:
                    self.disconnect()
                    reason = exc.data.get("reason") if isinstance(exc.data, dict) else None
                    return error(reason or "gateway_error", request_id=request)
                except (OSError, TimeoutError, ValueError, OverflowError) as exc:
                    self.disconnect()
                    if sent:
                        return error("outcome_unknown", request_id=request)
                    if attempt:
                        return self._transport_error(exc, port=self._resolve_port(), timeout_s=self._resolve_timeout(), include_char_id=False)


class Resident:
    def __init__(self):
        self.mode = os.environ.get("MAIVALLEY_RESIDENT", "clover").strip().lower()
        if self.mode != "both" and not is_valid_resident_id(self.mode):
            raise SystemExit("MAIVALLEY_RESIDENT must be a valid resident id (^[a-z0-9_-]{1,64}$) or both")
        self.companion_mode = os.environ.get("MAIVALLEY_COMPANION_MODE", "").strip().lower() in ("1", "true", "yes", "on")
        self.tools = tools_for(self.mode)
        # `both` stays strictly the legacy dual pair ("clover", "starter_uchi") for full backwards compatibility.
        cids = ("clover", "starter_uchi") if self.mode == "both" else (self.mode,)
        self.slots = {c: _SingleSlot(c, self.mode != "both", companion_mode=self.companion_mode) for c in cids}
        self.stop = threading.Event()
        self.worker = threading.Thread(target=self.heartbeat, daemon=True)
        self.worker.start()

    def slot_for(self, args: dict) -> _SingleSlot:
        if self.mode != "both":
            return self.slots[self.mode]
        target = args.get("resident", "clover")
        return self.slots[target if target in self.slots else "clover"]

    def heartbeat(self):
        while not self.stop.wait(4):
            for sl in self.slots.values():
                sl.heartbeat_once()

    def release_all(self):
        out = {}
        for cid, sl in self.slots.items():
            out[cid] = sl.release()
        return out[self.mode] if self.mode != "both" else {"ok": True, "released": out}

    def call(self, name: str, args: dict, target_exec_id: int = -1):
        if name == "release" and self.mode == "both" and "resident" not in args:
            return self.release_all()
        sl = self.slot_for(args)
        return sl.call(name, args, target_exec_id)

    def wait(self, args: dict, cancel: threading.Event, result: dict, session, sl: _SingleSlot):
        ## R3-14: a Partner wait_action is NOT terminal until the PINNED execution id has a terminal
        ## outcome. Polling runs HERE on the cancellable worker thread and the slot lock is held
        ## ONLY around each individual RPC - never across a sleep / loop - so
        ## `notifications/cancelled`, parallel requests and heartbeats are never blocked.
        if isinstance(result, dict) and result.get("ok") and "isle_activity" not in result:
            deadline = time.monotonic() + float(args.get("seconds", 15))
            target = int(result.get("target_execution_id", -1))
            while True:
                if not isinstance(result, dict) or not result.get("ok"):
                    return result
                if bool(result.get("terminal", False)):
                    return result
                left = deadline - time.monotonic()
                if left <= 0:
                    result["timed_out"] = True
                    return result
                if cancel.wait(min(0.4, max(0.05, left))):
                    return error("cancelled")
                with sl.lock:
                    if (not self.companion_mode) and session is not sl.client:
                        return error("session_ended")
                    result = sl.call("wait_action", args, target)
        deadline = time.monotonic() + args.get("seconds", 15)
        while result.get("ok"):
            state = result.get("isle_activity", {})
            for activity in [state.get("current", {}), *state.get("recent", [])]:
                if activity.get("action_id") == args["action_id"]:
                    break
            else:
                return error("unknown_action")
            left = deadline - time.monotonic()
            if activity["state"] != "running" or activity.get("phase") == args.get("phase") or left <= 0:
                return {"ok": True, "activity": activity, "timed_out": left <= 0 and activity["state"] == "running"
                        and activity.get("phase") != args.get("phase")}
            if cancel.wait(min(left, 0.5)):
                return error("cancelled")
            with sl.lock:
                if (not self.companion_mode) and session is not sl.client:
                    return error("session_ended")
                result = sl.call("wait_action", args)
        return result


def _valid_value(field, value):
    ftype = field["type"]
    if ftype == "string":
        if not isinstance(value, str) or not value or len(value) < field.get("minLength", 0):
            return False
        if "enum" in field and value not in field["enum"]:
            return False
        return True
    if ftype == "integer":
        return type(value) is int and field["minimum"] <= value <= field["maximum"]
    if ftype == "boolean":
        return type(value) is bool
    if ftype == "object":
        return isinstance(value, dict)
    if ftype == "array":
        if not isinstance(value, list):
            return False
        if "minItems" in field and len(value) < field["minItems"]:
            return False
        if "maxItems" in field and len(value) > field["maxItems"]:
            return False
        item_schema = field.get("items")
        if isinstance(item_schema, dict):
            return all(_valid_value(item_schema, item) for item in value)
        return True
    return True


def valid(schema, args):
    if not isinstance(args, dict) or not set(schema["required"]) <= args.keys() <= schema["properties"].keys():
        return False
    for key, value in args.items():
        if not _valid_value(schema["properties"][key], value):
            return False
    return True


def main():
    resident = Resident()
    write_lock = threading.Lock()
    waits_lock = threading.Lock()
    waits: dict[str | int, dict] = {}

    def send(rid, **payload):
        with write_lock:
            print(json.dumps({"jsonrpc": "2.0", "id": rid, **payload}, ensure_ascii=False), flush=True)

    def answer(rid, result):
        png = result.pop("data", None) if result.get("mimeType") == "image/png" else None
        content = [{"type": "text", "text": json.dumps(result, ensure_ascii=False)}]
        if png:
            content.append({"type": "image", "mimeType": "image/png", "data": png})
        send(rid, result={"content": content, "isError": not result["ok"]})

    def wait_action(rid, args, cancel, initial, session, sl):
        try:
            result = resident.wait(args, cancel, initial, session, sl)
        finally:
            with waits_lock:
                waits.pop(rid, None)
        if not cancel.is_set():
            answer(rid, result)

    def wait_interaction_worker(rid, args, cancel, sl, released_lease, start_stream_id, start_cursor):
        result = None
        try:
            result = sl.wait_interaction_run(
                args,
                cancel,
                released_lease=released_lease,
                start_stream_id=start_stream_id,
                start_cursor=start_cursor,
            )
        finally:
            # Retire the wait and commit its cursor together, serialized with cancellation.
            with sl.lock, waits_lock:
                waits.pop(rid, None)
                if not cancel.is_set() and result and result.get("ok"):
                    sl._record_event_cursor(
                        str(result.get("stream_id", "") or ""),
                        _as_nonneg_int(result.get("cursor")),
                    )
        if not cancel.is_set():
            answer(rid, result)

    try:
        for line in sys.stdin:
            try:
                msg = json.loads(line)
            except ValueError:
                send(None, error={"code": -32700, "message": "Parse error"})
                continue
            if not isinstance(msg, dict) or msg.get("jsonrpc") != "2.0" or not isinstance(msg.get("method"), str):
                send(None, error={"code": -32600, "message": "Invalid Request"})
                continue
            raw_params = msg.get("params")
            params = {} if raw_params is None else raw_params
            method = msg["method"]
            if "id" not in msg:
                if method == "notifications/cancelled" and isinstance(params, dict):
                    target = params.get("requestId")
                    if isinstance(target, (str, int)) and not isinstance(target, bool):
                        with waits_lock:
                            pending = waits.get(target)
                            if pending:
                                pending["cancel"].set()
                continue
            rid = msg["id"]
            if not isinstance(rid, (str, int)) or isinstance(rid, bool):
                send(None, error={"code": -32600, "message": "Invalid Request"})
            elif not isinstance(params, dict):
                send(rid, error={"code": -32602, "message": "Invalid params"})
            elif method == "initialize":
                version = params.get("protocolVersion")
                send(rid, result={"protocolVersion": version if version in ("2024-11-05", "2025-03-26", "2025-06-18", "2025-11-25") else "2025-11-25",
                                  "capabilities": {"tools": {}}, "serverInfo": {"name": "maivalley", "version": "1.4.0"}})
            elif method == "ping":
                send(rid, result={})
            elif method == "tools/list":
                send(rid, result={"tools": list(resident.tools.values())})
            elif method == "tools/call":
                name = params.get("name")
                raw_args = params.get("arguments")
                args = {} if raw_args is None else raw_args
                if not isinstance(name, str) or name not in resident.tools or not isinstance(args, dict):
                    send(rid, error={"code": -32602, "message": "Invalid tool or arguments"})
                elif (
                    resident.mode == "both"
                    ## R3-08: `wait_action` is available for the Partner too - only `try_on`
                    ## keeps the legacy `wrong_role` fence.
                    and name == "try_on"
                    and args.get("resident") == "starter_uchi"
                    and valid(resident.tools[name]["inputSchema"], {**args, "resident": "clover"})
                ):
                    answer(rid, error("wrong_role"))
                elif not valid(resident.tools[name]["inputSchema"], args):
                    send(rid, error={"code": -32602, "message": "Invalid tool or arguments"})
                elif name == "wait_action":
                    with waits_lock:
                        busy_wait = any(w.get("tool") == "wait_action" for w in waits.values())
                    if busy_wait:
                        answer(rid, error("wait_in_progress"))
                        continue
                    sl = resident.slot_for(args)
                    ## R3-08: validate STRICTLY for the SELECTED resident BEFORE spawning the
                    ## worker - a Clover `wait_action` without a non-empty `action_id` returns
                    ## `invalid_params` here instead of `KeyError` inside the worker thread.
                    bad_args = sl.validate_wait_action_args(args)
                    if bad_args is not None:
                        answer(rid, bad_args)
                        continue
                    # Acquire in input order so a pending wait cannot reclaim a released lease.
                    with sl.lock:
                        initial = sl.call(name, args)
                        session = sl.client
                    cancel_ev = threading.Event()
                    with waits_lock:
                        waits[rid] = {"cancel": cancel_ev, "tool": "wait_action", "cid": sl.cid}
                    t_args = (rid, args, cancel_ev, initial, session, sl)
                    threading.Thread(target=wait_action, args=t_args, daemon=True).start()
                elif name == "wait_interaction":
                    sl = resident.slot_for(args)
                    bad_args = sl.validate_wait_interaction_args(args)
                    if bad_args is not None:
                        answer(rid, bad_args)
                        continue
                    with waits_lock:
                        busy_wait = any(
                            w.get("tool") == "wait_interaction" and w.get("cid") == sl.cid
                            for w in waits.values()
                        )
                    if busy_wait:
                        answer(rid, error("wait_in_progress"))
                        continue
                    # Release any held lease synchronously in input order before yielding to autonomy.
                    released_lease = sl.release_if_leased(reason="wait_interaction")
                    tracked_sid, tracked_cur = sl._snapshot_event_cursor()
                    start_stream_id = args["stream_id"].strip() if "stream_id" in args else tracked_sid
                    if "cursor" in args:
                        start_cursor = args["cursor"]
                    elif "stream_id" in args and tracked_sid and start_stream_id != tracked_sid:
                        start_cursor = None
                    else:
                        start_cursor = tracked_cur
                    cancel_ev = threading.Event()
                    with waits_lock:
                        waits[rid] = {"cancel": cancel_ev, "tool": "wait_interaction", "cid": sl.cid}
                    t_args = (rid, args, cancel_ev, sl, released_lease, start_stream_id, start_cursor)
                    threading.Thread(target=wait_interaction_worker, args=t_args, daemon=True).start()
                else:
                    answer(rid, resident.call(name, args))
            else:
                send(rid, error={"code": -32601, "message": "Method not found"})
    finally:
        resident.stop.set()
        with waits_lock:
            active_cancels = [w["cancel"] for w in waits.values()]
        for cancel in active_cancels:
            cancel.set()
        resident.release_all()
        resident.worker.join()


if __name__ == "__main__":
    main()
