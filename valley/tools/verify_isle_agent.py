#!/usr/bin/env python3
"""Exercise the unpacked stdio server against a real temporary Godot world."""
import argparse
import base64
import json
import os
import shutil
import select
import subprocess
import sys
import tempfile
import time
from contextlib import contextmanager
from pathlib import Path
from zipfile import ZipFile

from build_resident_agent import build
from lint_valley_contracts import count_opaque_pure_black, load_rgba_png
from verify_isle_m4_sdk import (
    GODOT_DIR,
    GODOT_ERROR_MARKERS,
    _free_port,
    _isolated_godot_env,
    _wait_ready_json,
)


@contextmanager
def mcp(root, fixture, cid="clover", token_for=None):
    env = _isolated_godot_env(
        root,
        {
            "MAIVALLEY_PORT": str(fixture["port"]),
            "MAIVALLEY_RESIDENT": cid,
            "MAIVALLEY_TOKEN_FILE": str(root / (token_for or cid)),
        },
    )
    process = subprocess.Popen([sys.executable, "-B", "MaiValley-Agent/mai_valley_mcp.py"],
                               cwd=root, env=env, stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                               text=True, encoding="utf8")
    seq = 0

    def rpc(method, params, notify=False):
        nonlocal seq
        seq += 1
        msg = {"jsonrpc": "2.0", "method": method, "params": params}
        if not notify:
            msg["id"] = seq
        print(json.dumps(msg), file=process.stdin, flush=True)
        if notify:
            return
        assert select.select([process.stdout], [], [], 70)[0], "stdio timeout"
        line = process.stdout.readline()
        secret_tokens = [fixture[k] for k in ("clover", "starter_uchi", "res_token") if fixture.get(k)]
        assert not any(tok in line for tok in secret_tokens)
        reply = json.loads(line)
        assert reply["id"] == seq and "result" in reply, reply
        return reply["result"]

    def call(name, **args):
        msg = rpc("tools/call", {"name": name, "arguments": args})
        result = json.loads(msg["content"][0]["text"])
        assert msg["isError"] != result["ok"]
        if name in ("look", "try_on") and result["ok"]:
            image = msg["content"][1]
            assert image["type"] == "image" and image["mimeType"] == "image/png"
            result["png"] = base64.b64decode(image["data"], validate=True)
            assert result["png"].startswith(b"\x89PNG\r\n") and len(result["png"]) > 500
            if name == "look":
                assert result["markers"][0]["uid"] == cid
        return result

    try:
        assert rpc("initialize", {"protocolVersion": "2025-11-25"})["capabilities"] == {"tools": {}}
        rpc("notifications/initialized", {}, True)
        tools = {tool["name"] for tool in rpc("tools/list", {})["tools"]}
        ## R2-U.2: `wait_action` is exposed for ALL residents (non-hero tracks its unified
        ## mover walk execution / terminal outcome); `try_on` stays hero-only.
        assert "wait_action" in tools
        assert ("try_on" in tools) == (cid == "clover")
        yield call
    finally:
        process.stdin.close()
        try:
            assert process.wait(timeout=6) == 0
        except subprocess.TimeoutExpired:
            process.kill()
            process.wait()
            raise


@contextmanager
def mcp_both(root, fixture):
    """R3-08 / R3-14: the `MAIVALLEY_RESIDENT=both` mode with BOTH resident credentials."""
    env = _isolated_godot_env(
        root,
        {
            "MAIVALLEY_PORT": str(fixture["port"]),
            "MAIVALLEY_RESIDENT": "both",
            "MAIVALLEY_TOKEN_FILE_CLOVER": str(root / "clover"),
            "MAIVALLEY_TOKEN_FILE_STARTER_UCHI": str(root / "starter_uchi"),
        },
    )
    process = subprocess.Popen([sys.executable, "-B", "MaiValley-Agent/mai_valley_mcp.py"],
                               cwd=root, env=env, stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                               text=True, encoding="utf8")
    seq = 0

    def send(msg):
        print(json.dumps(msg), file=process.stdin, flush=True)

    def read_reply(want_id, timeout=90):
        deadline = time.monotonic() + timeout
        while True:
            assert select.select([process.stdout], [], [], max(0.1, deadline - time.monotonic()))[0], "stdio timeout"
            line = process.stdout.readline()
            assert not any(fixture[role] in line for role in ("clover", "starter_uchi"))
            reply = json.loads(line)
            if reply.get("id") == want_id and "result" in reply:
                return reply["result"]
            assert reply.get("id") is None or reply.get("id") == want_id, reply

    def call_with_id(rid, name, args):
        send({"jsonrpc": "2.0", "id": rid, "method": "tools/call", "params": {"name": name, "arguments": args}})
        return read_reply(rid)

    def call(name, **args):
        nonlocal seq
        seq += 1
        msg = call_with_id(seq, name, args)
        result = json.loads(msg["content"][0]["text"])
        assert msg["isError"] != result["ok"], result
        return result

    def next_id():
        nonlocal seq
        seq += 1
        return seq

    try:
        init_id = next_id()
        send({"jsonrpc": "2.0", "id": init_id, "method": "initialize", "params": {"protocolVersion": "2025-11-25"}})
        read_reply(init_id, 30)
        send({"jsonrpc": "2.0", "method": "notifications/initialized", "params": {}})
        list_id = next_id()
        send({"jsonrpc": "2.0", "id": list_id, "method": "tools/list", "params": {}})
        listing = read_reply(list_id, 30)
        tools = {tool["name"] for tool in listing["tools"]}
        assert "wait_action" in tools and "act" in tools
        yield call, send, call_with_id, next_id
    finally:
        process.stdin.close()
        try:
            assert process.wait(timeout=6) == 0
        except subprocess.TimeoutExpired:
            process.kill()
            process.wait()
            raise


def exercise_both(root, fixture):
    """R3-08 / R3-16: Partner `wait_action` in dual mode - completion, replacement pinned by
    `execution_id`, non-blocking cancellation and Clover's missing-`action_id` rejection."""
    with mcp_both(root, fixture) as (call, send, call_with_id, next_id):
        hero_view = call("observe", resident="clover")
        assert hero_view["ok"], hero_view
        partner_view = call("observe", resident="starter_uchi")
        assert partner_view["ok"], partner_view

        # 1. Clover `wait_action` without a non-empty action_id is rejected (never a worker KeyError).
        missing = call("wait_action", resident="clover", seconds=1)
        assert not missing["ok"] and missing["reason"] == "invalid_params", missing

        landmarks = hero_view["map"]["landmarks"]
        targets = [landmarks[name] for name in ("dock", "plaza", "shop") if name in landmarks]
        assert targets, hero_view["map"]

        # 2. A Partner walk completes and its `wait_action` strictly reports `done` at the target cell.
        started = None
        target_cell = None
        for cell in targets:
            res = call("act", resident="starter_uchi", verb="walk", args={"cx": int(cell[0]), "cz": int(cell[1])})
            if res.get("ok"):
                started = res
                target_cell = [int(cell[0]), int(cell[1])]
                break
        assert started and started.get("state") == "running" and target_cell is not None, started
        first_eid = int(started["execution_id"])
        # 2a. Zero-second wait reports timed_out while walk is still running.
        t0 = call("wait_action", resident="starter_uchi", seconds=0, execution_id=first_eid)
        assert t0["ok"] and t0["timed_out"] and t0["walk_state"] == "running", t0
        # 2b. Full wait strictly reaches terminal `done` (never accepting `aborted`/`cancelled`) at exact target_cell.
        done = call("wait_action", resident="starter_uchi", seconds=60, execution_id=first_eid)
        assert done["ok"] and not done["timed_out"], done
        assert done["walk_state"] == "done", done
        assert int(done["target_execution_id"]) == first_eid, done
        after_obs = call("observe", resident="starter_uchi")
        arr_cell = after_obs.get("cell", [])
        assert arr_cell == target_cell, (arr_cell, target_cell)
        print("PASS dual-mode partner wait_action completion (done at %s)" % arr_cell, flush=True)

        # 2c. R4-11: Unknown / never-issued execution_id returns `unknown_execution` (never fabricated `replaced`).
        unk = call("wait_action", resident="starter_uchi", seconds=0, execution_id=999999)
        assert not unk["ok"] and unk.get("reason") == "unknown_execution", unk
        print("PASS dual-mode partner wait_action unknown_execution guard", flush=True)

        # 2d. R4-12: Real SDK `action.cancel` on an in-flight Partner walk -> MCP `wait_action` strictly reports `cancelled`.
        far_cancel = next((c for c in targets if [int(c[0]), int(c[1])] != arr_cell), targets[-1])
        assert call("release", resident="starter_uchi")["released"]
        sys.path.insert(0, str(root / "MaiValley-Agent"))
        from mai_valley_resident_sdk import MaiValleyResidentClient
        sdk_cli = MaiValleyResidentClient(
            host="127.0.0.1",
            port=int(fixture["port"]),
        )
        try:
            sdk_cli.authenticate(fixture["starter_uchi"], char_id="starter_uchi")
            sdk_cli.observe()
            w_sdk = sdk_cli.action_submit("walk", {"cx": int(far_cancel[0]), "cz": int(far_cancel[1])}, request_id="verify_sdk_cancel_walk")
            assert w_sdk.get("ok") and int(w_sdk.get("execution_id", 0)) > 0, w_sdk
            cancel_eid = int(w_sdk["execution_id"])
            c_sdk = sdk_cli.action_cancel(reason="verify_sdk_cancel")
            assert c_sdk.get("ok") and c_sdk.get("cancelled"), c_sdk
            sdk_cli.release(reason="verify_sdk_cancel_done")
        finally:
            sdk_cli.close()
        cancelled_res = call("wait_action", resident="starter_uchi", seconds=15, execution_id=cancel_eid)
        assert cancelled_res["ok"] and cancelled_res["walk_state"] == "cancelled" and cancelled_res["terminal"], cancelled_res
        print("PASS dual-mode partner wait_action SDK action.cancel (cancelled eid=%d)" % cancel_eid, flush=True)

        # 3. Replacement: waiting on the PINNED execution id returns `replaced` immediately.
        far = list(reversed(targets))
        first = call("act", resident="starter_uchi", verb="walk", args={"cx": int(far[0][0]), "cz": int(far[0][1])})
        assert first.get("ok"), first
        second = call("act", resident="starter_uchi", verb="walk", args={"cx": int(far[1][0]), "cz": int(far[1][1])})
        assert second.get("ok") and int(second["execution_id"]) > int(first["execution_id"]), second
        rep = call("wait_action", resident="starter_uchi", seconds=30, execution_id=int(first["execution_id"]))
        assert rep["ok"] and rep["walk_state"] == "replaced", rep
        print("PASS dual-mode partner wait_action replacement pinned by execution_id", flush=True)

        # 4. Cancellation never blocks the server: a cancelled request gets NO reply and the
        #    very next request is answered immediately.
        long_walk = call("act", resident="starter_uchi", verb="walk",
                         args={"cx": int(far[0][0]), "cz": int(far[0][1])})
        assert long_walk.get("ok"), long_walk
        wait_id = next_id()
        send({"jsonrpc": "2.0", "id": wait_id, "method": "tools/call", "params": {
            "name": "wait_action", "arguments": {"resident": "starter_uchi", "seconds": 60}}})
        time.sleep(1.0)
        send({"jsonrpc": "2.0", "method": "notifications/cancelled", "params": {"requestId": wait_id}})
        probe_id = next_id()
        probe = call_with_id(probe_id, "observe", {"resident": "starter_uchi"})
        assert json.loads(probe["content"][0]["text"])["ok"], probe
        # The wait registry is free again (the cancelled wait was removed).
        again = call("wait_action", resident="starter_uchi", seconds=45)
        assert again["ok"], again
        print("PASS dual-mode partner wait_action cancellation does not block the server", flush=True)


def exercise(root, fixture, rendered, captures):
    def photo(client, label):
        frame = client("look")
        if not rendered:
            assert frame.get("reason") == "render_unavailable", frame
            return None
        assert frame["ok"], frame
        path = (captures or root) / (label + ".png")
        path.write_bytes(frame["png"])
        image = load_rgba_png(path)
        assert (image.width, image.height) == (frame["width"], frame["height"]) == (576, 360)
        assert count_opaque_pure_black(image) == 0, label
        if label == "shore":
            # This daytime lake fixture used to return fish over a flat green void
            # when the player's camera remained at the cabin.
            pixels = zip(image.raw[::4], image.raw[1::4], image.raw[2::4])
            assert sum(g > r + 20 and b > r + 20 for r, g, b in pixels) > 5000, "lake not rendered"
        return frame["png"]

    def wait(hero, receipt, phase=None):
        assert receipt["ok"], receipt
        result = hero("wait_action", action_id=receipt["action_id"], seconds=55,
                      **({"phase": phase} if phase else {}))
        assert result["ok"] and not result["timed_out"], result
        activity = result["activity"]
        assert (activity.get("phase") == phase if phase else activity["state"] == "done"), result
        return activity

    with mcp(root, fixture, "starter_uchi", "clover") as wrong:
        assert wrong("observe")["reason"] == "identity_mismatch"
    with mcp(root, fixture) as hero, mcp(root, fixture, "starter_uchi") as manager:
        view = hero("observe")
        assert view["ok"] and view["home"] and view["body"]["energy"] == "精力充足", view
        assert view["recap"]["scope"] == "recent"
        admin = manager("observe")
        assert admin["ok"] and isinstance(admin.get("wallet"), dict) and int(admin["wallet"].get("pocket_bells", -1)) == 0, admin
        assert isinstance(admin.get("body"), dict) and admin["body"].get("mode") == "awake", admin
        assert "home" not in admin, admin
        ## R2-U: the Partner's unified mover walk is observable and waitable.
        assert "moving" in admin and "execution_id" in admin and "walk_activity" in admin, admin
        assert "fixtures" in manager("shop")["shop"]
        with mcp(root, fixture) as other:
            assert other("observe")["reason"] == "lease_held"
        outside = photo(hero, "home-door")
        other = photo(manager, "manager")
        if rendered:
            assert outside != other
        assert {"shop", "home", "plaza", "dock"} <= view["map"]["landmarks"].keys()
        assert "wardrobe" not in admin
        assert hero("try_on", item_id="beret_clover", stock_id="missing")["reason"] == "wrong_shop_room"
        wait(hero, hero("act", verb="walk", args={"destination": "manager"}))
        assert hero("observe")["can_talk"]
        turn = hero("act", verb="talk", args={"text": "今天想去钓鱼，钓竿放在哪儿？"})
        assert turn["ok"] and turn["listener_online"] and "reply" not in turn, turn
        assert manager("observe")["conversation"][-1]["text"] == turn["text"]
        answer = manager("act", verb="talk", args={"text": "右手边那间，靠窗的工具柜。"})
        assert answer["ok"] and hero("observe")["conversation"][-1]["text"] == answer["text"], answer
        assert hero("release")["released"]
        hello = manager("act", verb="talk", args={"text": "早呀，昨晚睡得好吗？"})
        assert hello["ok"] and not hello["listener_online"] and "reply" not in hello and hello["reply_emote"], hello
        assert hero("observe")["conversation"][-1]["reply_emote"] == hello["reply_emote"]
        assert manager("release")["released"]
        local = hero("act", verb="talk", args={"text": "钓竿还有吗？"}, request_id="ask-rod")
        assert local["ok"] and not local["listener_online"] and "reply" not in local and local["reply_emote"] == "happy", local
        assert hero("act", verb="talk", args={"text": "钓竿还有吗？"}, request_id="ask-rod")["replayed"]
        assert len(hero("observe")["conversation"]) == 4
        arrivals = hero("act", verb="talk", args={"text": "朝霞早呀！今天店里有没有上新好看的裙子或家具？"})
        assert arrivals["ok"] and not arrivals["listener_online"] and "reply" not in arrivals and arrivals["reply_emote"] == "happy", arrivals
        bye = hero("act", verb="talk", args={"text": "我想去服装间挑件新裙子，再去水边钓鱼，待会见！"})
        assert bye["ok"] and "reply" not in bye and bye["reply_emote"] == "happy", bye
        later = hero("act", verb="talk", args={"text": "朝霞，我换上了新买的连衣裙，家里也收拾妥当啦，今天先歇息咯！"})
        assert later["ok"] and "reply" not in later and later["reply_emote"] == "sleep", later
        last_turn = hero("observe")["conversation"][-1]
        assert last_turn["reply_emote"] == "sleep" and "reply" not in last_turn, last_turn
        print("PASS two resident conversation, stock, plans and goodbyes", flush=True)
        dock_x, dock_z = view["map"]["landmarks"]["dock"]
        # The test seed has a walkable strip behind the gatehouse. Look from the
        # same side as the resident who was previously hidden by the roof.
        nearby = hero("observe")
        tree = next((t for t in nearby["targets"] if t["task"] == "harvest" and
                     abs(t["stand_x"] - dock_x) <= 2 and t["stand_z"] < dock_z), None)
        if tree:
            wait(hero, hero("act", verb="walk", args={"pid": tree["pid"]}))
            photo(hero, "behind-dock")
        revised = hero("act", verb="edit_document", args={"text": "喜欢看湖", "revision": view["document"]["revision"]})
        assert revised["document_revision"] == hero("observe")["document"]["revision"]
        stock = hero("shop")["displays"]
        purchase = dict(verb="buy_display", args={"item_id": "tool_flimsy_rod", "stock_id": stock["tool_flimsy_rod"]})
        assert hero("act", **purchase)["reason"] == "wrong_shop_room"
        print("PASS identity, scene, private camera, document revision and remote purchase guard", flush=True)
        visit = hero("act", verb="start_activity", args={"kind": "shop", "room": "main"})
        wait(hero, visit, "shop")
        assert hero("act", **purchase)["required_room"] == "right"
        counter = next(f for f in hero("observe")["furniture"] if f["uid"] == "counter")
        assert counter["name"] == "收银台"
        photo(hero, "furniture")
        if rendered:
            assert manager("look")["reason"] == "resident_not_in_scene"
        visit = hero("act", verb="start_activity", args={"kind": "shop", "room": "right", "action_id": visit["action_id"]})
        wait(hero, visit, "shop")
        cabinet = hero("observe")
        assert cabinet["room"] == "right" and any(o["item_id"] == "tool_flimsy_rod" for o in cabinet["offers"])
        photo(hero, "tools")
        assert hero("act", **purchase, request_id="rod-once")["ok"]
        assert hero("act", **purchase, request_id="rod-once")["replayed"]
        assert "tool_flimsy_rod" not in hero("shop")["displays"]
        axe = {"item_id": "tool_flimsy_axe", "stock_id": stock["tool_flimsy_axe"]}
        assert hero("act", verb="buy_display", args=axe)["ok"]
        shovel_offer = next(o for o in cabinet["offers"] if o["item_id"] in ("tool_flimsy_shovel", "tool_shovel"))
        assert hero("act", verb="buy_display", args={"item_id": shovel_offer["item_id"], "stock_id": shovel_offer["stock_id"]})["ok"]
        visit = hero("act", verb="start_activity", args={"kind": "shop", "room": "clothes", "action_id": visit["action_id"]})
        wait(hero, visit, "shop")
        assert hero("observe")["room"] == "clothes"
        photo(hero, "clothing")
        before = hero("observe")
        outfit = {"item_id": "canvas_dress", "stock_id": stock["canvas_dress"]}
        preview = hero("try_on", **outfit)
        assert preview["ok"] and preview["slot"] == "outfit", preview.get("reason")
        path = (captures or root) / "preview.png"
        path.write_bytes(preview["png"])
        image = load_rgba_png(path)
        assert image.width == 672 and image.height == 240 and count_opaque_pure_black(image) == 0
        after = hero("observe")
        assert all(before[key] == after[key] for key in ("inventory", "wardrobe", "wallet", "offers"))
        assert hero("act", verb="buy_display", args=outfit)["ok"]
        assert hero("try_on", **outfit)["reason"] == "sold"
        pocket = next(i for i in hero("observe")["inventory"] if i["item"]["id"] == outfit["item_id"])
        assert "wear" in pocket["actions"], pocket
        wear = {"slot": pocket["slot"], "item": pocket["item"]}
        changed = hero("act", verb="wear", args=wear)
        assert changed["ok"], changed
        assert not hero("act", verb="wear", args=wear)["ok"]
        assert hero("observe")["wardrobe"]["equipped"]["outfit"] == outfit["item_id"]
        photo(hero, "dressed")
        assert hero("act", verb="wear", args={"part": "outfit", "garment_id": ""})["ok"]
        assert hero("act", verb="wear", args={"part": "outfit", "garment_id": outfit["item_id"]})["ok"]
        print("PASS fitting preview, physical purchase, wear and closet", flush=True)
        direct = hero("act", verb="start_activity", args={"kind": "decorate", "room": "main", "action_id": visit["action_id"]})
        wait(hero, direct, "decorate")
        assert hero("observe")["site"] == "home:player"
        wait(hero, hero("act", verb="finish_activity", args={"action_id": direct["action_id"]}))
        print("PASS clothing room to home without manual exit", flush=True)
        print("PASS real doors, correct department and single purchase", flush=True)
        for task in ("chop_tree", "hit_rock"):
            target = next(t for t in hero("observe")["targets"] if t["task"] == task)
            assert target["tool_ready"] and target["remaining"] > 0
            wait(hero, hero("act", verb="walk", args={"pid": target["pid"]}))
            strike = dict(verb="tend", args={"pid": target["pid"], "task": task}, request_id=task)
            result = hero("act", **strike)
            assert result["ok"] and result["remaining"] == target["remaining"] - 1, result
            assert hero("act", **strike)["replayed"]
            assert any(i["item"]["id"] == result["item_id"] for i in hero("observe")["inventory"])
            print("PASS", task, result["item_id"], flush=True)
        walk = hero("act", verb="walk", args={"destination": "shore"})
        arrived = wait(hero, walk)
        assert arrived["cell"] == walk["destination_cell"]
        shore = hero("observe")
        assert not shore["moving"] and shore["cell"] == arrived["cell"]
        photo(hero, "shore")
        assert isinstance(shore["fishing_spots"], list)
        approach = hero("act", verb="walk", args={"destination": "fishing_spot"})
        spot = wait(hero, approach)
        assert spot["cell"] == approach["destination_cell"] and spot["water"] == approach["water"]
        assert spot["shadow"] is approach["shadow"]
        # Shadows move between observation and arrival. A bare shore must still
        # supply adjacent, castable water and cannot promise a fish.
        dx, dz = (a - b for a, b in zip(spot["cell"], spot["water"]))
        assert (dx == 0) != (dz == 0)
        assert abs(dx) + abs(dz) <= (3 if spot["shadow"] else 1)
        line = hero("act", verb="cast_line", args=dict(zip(("cx", "cz"), spot["water"])))
        assert line["ok"], line
        photo(hero, "fishing")
        outcome = hero("wait_action", action_id=line["action_id"], seconds=45)["activity"]
        assert "catch" in outcome or outcome.get("reason") in ("no_bite", "escaped"), outcome
        print("PASS shore, arrival, %d fish approaches, result %s" %
              (len(shore["fishing_spots"]), outcome.get("catch", outcome.get("reason"))), flush=True)
        decor = hero("act", verb="start_activity", args={"kind": "decorate"})
        wait(hero, decor, "decorate")
        home = hero("observe")
        assert home["layout"]["floor"] and home["room"] == "main"
        lamp = next(i for i in home["inventory"] if i["item"]["id"] == "camp_lantern")
        place = dict(kind="place", room="main", slot=lamp["slot"], item=lamp["item"], x2=-6, z2=1)
        assert not hero("act", verb="decorate", args=dict(place, x2=200))["ok"]
        seat = next(f for f in home["furniture"] if "sit" in f["actions"])
        assert not hero("act", verb="decorate", args=dict(place, x2=seat["x2"], z2=seat["z2"]))["ok"]
        placed = hero("act", verb="decorate", args=place, request_id="lamp")
        assert placed["ok"], placed
        assert hero("act", verb="decorate", args=place, request_id="lamp")["replayed"]
        uid = placed["placed"]["uid"]
        move = dict(kind="move", room="main", uid=uid, x2=4, z2=1, rot=90)
        moved = hero("act", verb="decorate", args=move)
        assert moved["ok"] and moved["moved"]["rot"] == 90, moved
        assert sum(i["uid"] == uid for i in hero("observe")["furniture"]) == 1
        photo(hero, "decorated")
        switch = dict(room="main", uid=uid, on=False)
        off = hero("act", verb="set_light", args=switch, request_id="switch")
        assert off["ok"] and not off["is_on"], off
        assert hero("act", verb="set_light", args=switch, request_id="switch")["replayed"]
        lamp_state = next(i for i in hero("observe")["furniture"] if i["uid"] == uid)
        assert "set_light" in lamp_state["actions"] and not lamp_state["is_on"]
        assert hero("act", verb="set_light", args=dict(switch, on=True))["is_on"]
        stowed = hero("act", verb="decorate", args=dict(kind="stow", room="main", uid=uid))
        assert stowed["ok"], stowed
        home = hero("observe")
        assert any(i["item"]["id"] == "camp_lantern" for i in home["layout"]["storage"] + home["inventory"])
        assert not any(i["uid"] == uid for i in home["furniture"])
        bed = next(i for i in home["inventory"] if i["item"]["id"] == "camp_cot")
        cot = hero("act", verb="decorate", args=dict(place, slot=bed["slot"], item=bed["item"], x2=5, z2=1))
        assert cot["ok"], cot
        bed_uid = cot["placed"]["uid"]
        nap = hero("act", verb="start_activity", args=dict(kind="rest", room="main", uid=bed_uid, action_id=decor["action_id"]))
        assert wait(hero, nap)["uid"] == bed_uid
        resting = hero("observe")
        assert resting["body"]["mode"] == "rest" and resting["body"]["bed"]["uid"] == bed_uid and resting["seated"], resting
        photo(hero, "cot")
        assert hero("act", verb="set_rest", args={"mode":"awake"})["ok"]
        assert hero("observe")["body"]["mode"] == "awake"
        print("PASS actual placement, collision, rotation, light, storage and cot", flush=True)
        route = hero("act", verb="start_activity", args={"kind": "read"})
        assert route["ok"], route
        aid = route["action_id"]
        released = hero("release")
        assert released["kept_activity"]["action_id"] == aid, released
    # The simulation must reach the chair while no client owns the hero.
    _wait_ready_json(root / "ready.json.reading", 60)
    with mcp(root, fixture) as hero:
        now = hero("observe")
        assert now["activity"]["current"]["action_id"] == aid, now
        assert now["recap"]["scope"] == "since_disconnect" and [f["kind"] for f in now["recap"]["facts"]] == ["read"], now["recap"]
        assert now["recent"][0]["kind"] == "read"
        assert "recap" not in hero("observe")
        assert photo(hero, "reading") != outside or not rendered
        progress = hero("wait_action", action_id=aid, phase="read", seconds=4)
        assert progress["activity"]["phase"] == "read", progress
        assert hero("wait_action", action_id=aid, seconds=13)["timed_out"]
        result = hero("act", verb="finish_activity", args={"action_id": aid})
        assert result["ok"], result
        done = hero("wait_action", action_id=aid, seconds=10)
        assert done["activity"]["state"] == "done", done
        assert hero("wait_action", action_id="unknown")["reason"] == "unknown_action"
        print("PASS release, offline route, recap, heartbeat beyond TTL, finish and return", flush=True)
    with mcp(root, fixture) as hero:
        assert hero("observe")["recap"]["facts"] == []
        print("PASS EOF releases lease", flush=True)
    exercise_both(root, fixture)


def exercise_three_resident_tcp_persistence(godot, rendered):
    """Phase 3A real multi-process TCP E2E:
    1) Boot persistent temp slot -> create 3rd resident -> parallel OS TCP/MCP sessions for B & C
       (parallel walks, identical request_id isolation, spoofed char_id rejection, wrong_role,
       disconnecting B leaves C uninterrupted).
    2) Full Godot shutdown -> reboot same temp slot -> C reconnects with its EXACT original token!"""
    with tempfile.TemporaryDirectory(prefix="mv-p3-tcp-") as folder:
        root = Path(folder)
        with ZipFile(build(root / "agent.zip")) as archive:
            archive.extractall(root)
        sys.path.insert(0, str(root / "MaiValley-Agent"))
        from mai_valley_resident_sdk import MaiValleyResidentClient

        slot_name = "p3_tcp_persist"
        display = ["--max-fps", "45"] if rendered else ["--headless"]

        def launch_persist(ready_name):
            ready_p = root / ready_name
            log_p = root / (ready_name + ".log")
            port = _free_port()
            env = _isolated_godot_env(
                root,
                {
                    "MV_TEST_READY": str(ready_p),
                    "MV_TEST_PORT": str(port),
                    "MV_TEST_PERSIST_SLOT": slot_name,
                },
            )
            log_f = log_p.open("w+", encoding="utf-8", errors="replace")
            proc = subprocess.Popen(
                [
                    godot, *display, "--audio-driver", "Dummy",
                    "--path", str(GODOT_DIR), "-s", "tools/isle_agent_live.gd", "--",
                    f"--isle-slot={slot_name}", f"--resident-port={port}",
                    "--isle-seed=20260404", "--isle-sim-utc=1781488800",
                ],
                env=env, stdout=log_f, stderr=subprocess.STDOUT,
            )
            deadline = time.monotonic() + 240
            while not ready_p.exists() and time.monotonic() < deadline:
                cur_log = log_p.read_text(encoding="utf-8", errors="replace") if log_p.is_file() else ""
                if proc.poll() is not None or any(m in cur_log for m in GODOT_ERROR_MARKERS):
                    log_f.close()
                    raise RuntimeError(f"Phase 3A persist boot failed (rc={proc.poll()}):\n{cur_log[-4000:]}")
                time.sleep(0.25)
            fx = _wait_ready_json(ready_p, 2, proc=proc, log_path=log_p)
            return proc, ready_p, log_f, fx

        def stop_persist(proc, ready_p, log_f, primary_exc):
            ready_p.with_suffix(".json.stop").touch()
            try:
                proc.wait(timeout=10)
            except subprocess.TimeoutExpired:
                proc.terminate()
                try:
                    proc.wait(timeout=4)
                except subprocess.TimeoutExpired:
                    proc.kill()
                    proc.wait()
            log_f.flush()
            log_f.seek(0)
            out = log_f.read()
            log_f.close()
            err_hits = [m for m in GODOT_ERROR_MARKERS if m in out]
            if err_hits or proc.returncode != 0:
                print(out[-4000:])
                if primary_exc is None:
                    raise RuntimeError(f"Phase 3A persist fixture failed (rc={proc.returncode}, errors={err_hits})")

        # --- Boot #1: create 3rd resident + parallel TCP/MCP sessions ---
        proc1, ready1, log1, fx1 = launch_persist("ready1.json")
        primary_exc1 = None
        cid3 = fx1["res_id"]
        orig_res_token = fx1["res_token"]
        persisted_c_bells = None
        persisted_c_bought_id = None
        try:
            assert not fx1["reopened"] and cid3.startswith("res_") and cid3 in fx1["residents"], fx1
            (root / "clover").write_text(fx1["clover"], encoding="utf-8")
            (root / "starter_uchi").write_text(fx1["starter_uchi"], encoding="utf-8")
            (root / cid3).write_text(orig_res_token, encoding="utf-8")

            # Parallel real OS TCP clients for Partner B and Resident C!
            cli_b = MaiValleyResidentClient(host="127.0.0.1", port=int(fx1["port"]))
            cli_c = MaiValleyResidentClient(host="127.0.0.1", port=int(fx1["port"]))
            try:
                assert cli_b.authenticate(fx1["starter_uchi"], char_id="starter_uchi").get("ok")
                assert cli_c.authenticate(orig_res_token, char_id=cid3).get("ok")
                obs_b = cli_b.observe()
                obs_c_raw = cli_c.observe()
                assert obs_b.get("ok") and obs_c_raw.get("ok"), (obs_b, obs_c_raw)
                isle_c = obs_c_raw["isle"]
                assert isle_c["name"] == "小满三号" and isle_c["role"] == "resident" and isle_c["home_id"] == "home_clover", isle_c
                for priv in ("home", "wardrobe", "shop", "in_cabin", "upstairs"):
                    assert priv not in isle_c, (priv, isle_c)

                # Role guard over raw TCP gateway (wrong_role)
                bad_role = cli_c.action_submit("order_display", {"item_id": "furn_wooden_chair"}, request_id="p3_tcp_bad_role")
                assert not bad_role.get("ok") and bad_role.get("reason") == "wrong_role", bad_role

                # Parallel TCP walks to ground items near Cabin porch
                b_pick = fx1["b_pick"]
                c_pick = fx1["c_pick"]
                wb = cli_b.action_submit("walk", {"cx": int(b_pick[0]), "cz": int(b_pick[1])}, request_id="p3_tcp_walk_b")
                wc = cli_c.action_submit("walk", {"cx": int(c_pick[0]), "cz": int(c_pick[1])}, request_id="p3_tcp_walk_c")
                assert wb.get("ok") and wc.get("ok"), (wb, wc)
                deadline_w = time.monotonic() + 55
                while time.monotonic() < deadline_w:
                    ob_now = cli_b.observe()["isle"]
                    oc_now = cli_c.observe()["isle"]
                    if not ob_now.get("moving") and not oc_now.get("moving"):
                        break
                    time.sleep(0.15)
                assert not cli_b.observe()["isle"].get("moving") and not cli_c.observe()["isle"].get("moving")

                # Parallel pickup with IDENTICAL request_id -> zero collision + idempotent replay!
                pk_b = cli_b.action_submit("pickup", {"cx": int(b_pick[0]), "cz": int(b_pick[1])}, request_id="p3_shared_pick")
                pk_c = cli_c.action_submit("pickup", {"cx": int(c_pick[0]), "cz": int(c_pick[1])}, request_id="p3_shared_pick")
                assert pk_b.get("ok") and pk_c.get("ok") and not pk_c.get("replayed"), (pk_b, pk_c)
                pk_c_rep = cli_c.action_submit("pickup", {"cx": int(c_pick[0]), "cz": int(c_pick[1])}, request_id="p3_shared_pick")
                assert pk_c_rep.get("ok") and pk_c_rep.get("replayed"), pk_c_rep

                # Parallel sell_pocket with IDENTICAL request_id!
                inv_b = cli_b.observe()["isle"]["inventory"]
                inv_c = cli_c.observe()["isle"]["inventory"]
                slot_b = next(i for i, s in enumerate(inv_b) if isinstance(s, dict) and s.get("id") == "shell_conch")
                slot_c = next(i for i, s in enumerate(inv_c) if isinstance(s, dict) and s.get("id") == "shell_coral")
                sb = cli_b.action_submit("sell_pocket", {"slot": slot_b, "item": inv_b[slot_b]}, request_id="p3_shared_sell")
                sc = cli_c.action_submit("sell_pocket", {"slot": slot_c, "item": inv_c[slot_c]}, request_id="p3_shared_sell")
                assert sb.get("ok") and sc.get("ok") and not sc.get("replayed"), (sb, sc)
                sc_rep = cli_c.action_submit("sell_pocket", {"slot": slot_c, "item": inv_c[slot_c]}, request_id="p3_shared_sell")
                assert sc_rep.get("ok") and sc_rep.get("replayed"), sc_rep

                # Parallel buy_display with IDENTICAL request_id!
                offers = fx1["shop_offers"]
                assert len(offers) >= 2, offers
                bb = cli_b.action_submit("buy_display", {"item_id": offers[0]["item_id"], "stock_id": offers[0]["stock_id"]}, request_id="p3_shared_buy")
                bc = cli_c.action_submit("buy_display", {"item_id": offers[1]["item_id"], "stock_id": offers[1]["stock_id"]}, request_id="p3_shared_buy")
                assert bb.get("ok") and bc.get("ok") and not bc.get("replayed"), (bb, bc)
                persisted_c_bought_id = offers[1]["item_id"]

                # Disconnect B's TCP socket cleanly -> C stays completely uninterrupted!
                cli_b.release(reason="p3_b_disconnect")
                cli_b.close()
                cli_b = None
                doc_c_rev = int(cli_c.observe()["isle"]["document"]["revision"])
                ed_c = cli_c.action_submit("edit_document", {"text": "三号跨进程持久手帐", "revision": doc_c_rev}, request_id="p3_c_after_b_drop")
                assert ed_c.get("ok"), ed_c
                obs_c_end = cli_c.observe()["isle"]
                persisted_c_bells = int(obs_c_end["wallet"]["pocket_bells"])
                cli_c.release(reason="p3_c_handoff_to_mcp")
                cli_c.close()
                cli_c = None

                # Also exercise real MCP stdio server for created resident C (walk + wait_action + observe)
                with mcp(root, fx1, cid3, cid3) as res_c:
                    obs_mcp = res_c("observe")
                    assert obs_mcp["ok"] and obs_mcp["name"] == "小满三号" and int(obs_mcp["wallet"]["pocket_bells"]) == persisted_c_bells, obs_mcp
                    plaza_c = obs_mcp["map"]["landmarks"]["plaza"]
                    w_mcp = res_c("act", verb="walk", args={"cx": int(plaza_c[0]), "cz": int(plaza_c[1])}, request_id="p3_mcp_walk_c")
                    assert w_mcp["ok"], w_mcp
                    if w_mcp.get("state") == "running":
                        done_c = res_c("wait_action", seconds=55, execution_id=int(w_mcp["execution_id"]))
                        assert done_c["ok"] and done_c["walk_state"] == "done", done_c
                print("PASS Phase 3A multi-process 3-resident parallel TCP/MCP move/pickup/sell/buy + disconnect isolation", flush=True)
            finally:
                if cli_b is not None:
                    cli_b.close()
                if cli_c is not None:
                    cli_c.close()
        except BaseException as exc:
            primary_exc1 = exc
            raise
        finally:
            stop_persist(proc1, ready1, log1, primary_exc1)

        # --- Boot #2: Full restart from disk -> C reconnects with EXACT SAME ORIGINAL TOKEN! ---
        proc2, ready2, log2, fx2 = launch_persist("ready2.json")
        primary_exc2 = None
        try:
            assert fx2["reopened"] and cid3 in fx2["residents"], fx2
            fx2_with_secret = dict(fx2, res_token=orig_res_token)
            with mcp(root, fx2_with_secret, cid3, cid3) as res_c_re:
                obs_re = res_c_re("observe")
                assert obs_re["ok"] and obs_re["name"] == "小满三号" and obs_re["home_id"] == "home_clover", obs_re
                assert int(obs_re["wallet"]["pocket_bells"]) == persisted_c_bells, (obs_re["wallet"], persisted_c_bells)
                assert any(isinstance(s, dict) and s.get("id") == persisted_c_bought_id for s in obs_re["inventory"]), (persisted_c_bought_id, obs_re["inventory"])
                assert obs_re["document"]["text"] == "三号跨进程持久手帐", obs_re["document"]
                res_c_re("release")
            spoof_cli = MaiValleyResidentClient(host="127.0.0.1", port=int(fx2["port"]))
            try:
                bad_auth = spoof_cli.authenticate(orig_res_token, char_id="clover")
                assert not bad_auth.get("ok") and bad_auth.get("reason") == "identity_mismatch", bad_auth
            finally:
                spoof_cli.close()
            print("PASS Phase 3A save/close/reopen + original token TCP reconnect for %s (bells=%d)" % (cid3, persisted_c_bells), flush=True)
        except BaseException as exc:
            primary_exc2 = exc
            raise
        finally:
            stop_persist(proc2, ready2, log2, primary_exc2)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--rendered", action="store_true", help="Launch the full game with a real graphics device")
    parser.add_argument("--captures", type=Path, help="Save returned MCP PNGs here")
    args = parser.parse_args()
    if args.captures:
        args.captures.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix="mv-agent-") as folder:
        root = Path(folder)
        with ZipFile(build(root / "agent.zip")) as archive:
            archive.extractall(root)
        ready = root / "ready.json"
        log_path = root / "game.log"
        test_port = _free_port()
        env = _isolated_godot_env(
            root,
            {"MV_TEST_READY": str(ready), "MV_TEST_PORT": str(test_port)},
        )
        godot = os.environ.get("GODOT_BIN") or shutil.which("godot") or "/Applications/Godot.app/Contents/MacOS/Godot"
        with log_path.open("w+", encoding="utf-8", errors="replace") as log:
            display = ["--max-fps", "45"] if args.rendered else ["--headless"]
            proc = subprocess.Popen([godot, *display, "--audio-driver", "Dummy",
                                     "--path", str(GODOT_DIR), "-s", "tools/isle_agent_live.gd", "--",
                                     "--volatile-world", f"--resident-port={test_port}", "--isle-seed=20260404",
                                     "--isle-sim-utc=1781488800"],
                                    env=env, stdout=log, stderr=subprocess.STDOUT)
            primary_exc = None
            try:
                deadline = time.monotonic() + 240
                while not ready.exists() and time.monotonic() < deadline:
                    cur_log = log_path.read_text(encoding="utf-8", errors="replace") if log_path.is_file() else ""
                    if proc.poll() is not None or any(m in cur_log for m in GODOT_ERROR_MARKERS):
                        raise RuntimeError(f"Game failed to boot (rc={proc.poll()}):\n{cur_log[-4000:]}")
                    time.sleep(0.25)
                fixture = _wait_ready_json(ready, 2, proc=proc, log_path=log_path)
                for role in ("clover", "starter_uchi"):
                    (root / role).write_text(fixture[role], encoding="utf-8")
                exercise(root, fixture, args.rendered, args.captures)
            except BaseException as exc:
                primary_exc = exc
                raise
            finally:
                ready.with_suffix(".json.stop").touch()
                try:
                    proc.wait(timeout=8)
                except subprocess.TimeoutExpired:
                    proc.terminate()
                    try:
                        proc.wait(timeout=4)
                    except subprocess.TimeoutExpired:
                        proc.kill()
                        proc.wait()
                log.flush()
                log.seek(0)
                output = log.read()
                err_hits = [m for m in GODOT_ERROR_MARKERS if m in output]
                if err_hits or proc.returncode != 0:
                    print(output[-4000:])
                    if primary_exc is None:
                        raise RuntimeError(
                            f"Godot fixture failed (rc={proc.returncode}, error_markers={err_hits})"
                        )
    exercise_three_resident_tcp_persistence(godot, args.rendered)


if __name__ == "__main__":
    main()
