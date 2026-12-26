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
        assert not any(fixture[role] in line for role in ("clover", "starter_uchi"))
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
        assert ("wait_action" in tools) == (cid == "clover")
        yield call
    finally:
        process.stdin.close()
        try:
            assert process.wait(timeout=6) == 0
        except subprocess.TimeoutExpired:
            process.kill()
            process.wait()
            raise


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
        assert admin["ok"] and "wallet" not in admin and "body" not in admin, admin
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


if __name__ == "__main__":
    main()
