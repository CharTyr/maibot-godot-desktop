#!/usr/bin/env python3
"""Three real Godot processes against a temporary local-only RoomDO."""
import argparse
import base64
import hashlib
import json
import time
import urllib.error
import urllib.request
from concurrent.futures import ThreadPoolExecutor

from verify_tabletop_harbor_e2e import (
    GodotTabletopClient, TempWranglerServer, _ensure_godot_class_cache, _find_godot_bin,
)


class Visitor(GodotTabletopClient):
    driver = "res://tools/home_visit_e2e_driver.gd"

    def run(self, action, **kwargs):
        result = self.call(action, **kwargs)
        if not result.get("ok"):
            raise AssertionError((self.role, action, result))
        return result

    def wait(self, condition, timeout=18, **kwargs):
        deadline = time.monotonic() + timeout
        while time.monotonic() < deadline:
            state = self.run("home_state", **kwargs)
            if condition(state):
                return state
            time.sleep(.15)
        raise AssertionError((self.role, "timeout", {k: v for k, v in state.items() if k != "stock"}))


def verify_blobs(url, root_hash):
    def read(key):
        with urllib.request.urlopen(f"{url}/blob/{key}", timeout=5) as response:
            raw = response.read()
        assert len(raw) <= 24576 and hashlib.sha256(raw).hexdigest() == key
        if key == root_hash:
            assert len(raw) < 2048
        return json.loads(raw)

    root = read(root_hash)
    for role in ("terrain_chunk", "outdoor_world_chunk", "interiors_and_shop_chunk", "assets"):
        bands = {}
        for key in read(root[role])["parts"]:
            part = read(key)
            bands.setdefault(part["band"], bytearray()).extend(base64.b64decode(part["data"]))
        for raw in bands.values():
            json.loads(raw)
            for field in ("priv_pem", "documents", "storage_items", "letters", "wallet", "home_pending"):
                assert json.dumps(field).encode() not in raw, field


def assert_private(url, source):
    try:
        with urllib.request.urlopen(f"{url}/blob/{source}", timeout=5):
            raise AssertionError("play-only source exposed in public CAS")
    except urllib.error.HTTPError as exc:
        assert exc.code == 404, exc


def verify_private_gifts(server, clients, boxes):
    host, a, b = clients
    for c in clients:
        c.run("gift_meet")
    for (owner, box), recipient, spectator in zip(boxes, (b, host), (a, b)):
        def drop():
            result = owner.run("drop_tabletop_gift", box_id=box["id"], gx=-99999, gz=-99999)
            assert box["source"] not in json.dumps(result["drop_payload"])
            assert "private_rules" not in result["drop_payload"]
            assert_private(server.base_url, box["source"])
            return result["drop_uid"]

        first = drop()
        owner.run("gift_reclaim", uid=first, box=box["id"])
        assert_private(server.base_url, box["source"])
        uid = drop()
        recipient.run("wait_drop", drop_uid=uid)
        claimed = recipient.run("claim_tabletop_gift", drop_uid=uid, expect_box_id=box["id"], call_timeout_s=26)
        meta = claimed["gift_slot"]["meta"]
        assert meta["harbor_gift"] and meta["sell_price_override"] == 0
        spectator.run("gift_observe", uid=uid, source=box["source"])
        owner.wait(lambda s: not s["escrow"])
        recipient.run("gift_readonly", box=claimed["local_box_id"])
        table = recipient.run("open_harbor_table_pocket", box_id=claimed["local_box_id"])
        recipient.run("send_table_leave", table_id=table["table_id"])
        assert_private(server.base_url, box["source"])
    print("PASS private host and guest gifts: reclaim, winner-only transfer, spectator isolation, playable, source 404")


def verify_gift_crashes(godot, server):
    clients = []

    def client(role):
        c = Visitor(godot_bin=godot, role=role, harbor_url=server.base_url,
                    player_name=role, home_name=role + "岛")
        clients.append(c)
        return c

    def crash(c, reason, **kwargs):
        with ThreadPoolExecutor(1) as pool:
            task = pool.submit(c.call, "gift_crash", **kwargs)
            until = time.monotonic() + 10
            while not any("GIFT_BARRIER " + reason in line for line in c.logs):
                assert not task.done(), task.result()
                assert time.monotonic() < until, c.logs[-12:]
                time.sleep(.03)
            c.proc.kill()
            assert c.proc.wait(timeout=6) != 0
            assert isinstance(task.exception(timeout=5), RuntimeError)
            print("PASS SIGKILL after durable", reason, flush=True)

    try:
        host, sender, receiver = map(client, ("keeper","sender","receiver"))
        for c in clients:
            assert c.start()["ok"]
            c.run("home_prepare")
        box = sender.run("home_pocket_box", id="box_unsent")["id"]
        sent = sender.run("home_pocket_box", id="box_received")["id"]
        other = host.run("home_pocket_box", id="box_reserved")["id"]
        room = host.run("home_open",call_timeout_s=40)
        for c in (sender,receiver):
            c.run("home_join",code=room["code"],call_timeout_s=40)
        for c in clients:
            c.run("gift_meet")
        uid = sender.run("drop_tabletop_gift",box_id=sent,gx=-99999,gz=-99999)["drop_uid"]
        local = receiver.run("claim_tabletop_gift",drop_uid=uid,expect_box_id=sent,call_timeout_s=26)["local_box_id"]
        crash(sender,"harbor_drop_escrow",box=box)
        uid = host.run("drop_tabletop_gift",box_id=other,gx=-99999,gz=-99999)["drop_uid"]
        time.sleep(.4)
        crash(receiver,"reserve_tabletop_claim",uid=uid)
        host.run("home_end")
        host.run("home_idle",call_timeout_s=40)
        host.run("home_finalized",box=other)
        for attempt in range(2):
            for old, boxes in [(sender,[box,sent]),(receiver,[local,other])]:
                c = client(old.role + str(attempt))
                c.save_dir = old.save_dir
                assert c.start()["harbor_pass_unlocked"]
                c.run("home_idle",call_timeout_s=40)
                state = c.run("gift_audit",boxes=boxes)
                print(old.role,attempt,state,flush=True)
                assert state["counts"] == [1,0], state
                assert not any(state[k] for k in ("reserved","unsettled","escrow","routes")), state
                if not attempt and old is sender:
                    assert any("never_received" in x.values() for x in state["welcomes"]), state
                c.stop()
                assert c.proc.returncode == 0
        print("PASS two gift reboots: exact refund, claimed not refunded, no stale slots or routes")
    finally:
        for c in reversed(clients):
            c.stop()
            assert not any("SCRIPT ERROR" in line or line.startswith("ERROR:") for line in c.logs), c.logs[-12:]


def verify_recovery(godot, server):
    """One unresolved reservation must not starve an approved order after process death."""
    clients = []

    def client(role):
        c = Visitor(godot_bin=godot, role=role, harbor_url=server.base_url,
                    player_name=role, home_name=role + "岛")
        clients.append(c)
        return c

    try:
        first, second, buyer = map(client, ("north", "south", "buyer"))
        with ThreadPoolExecutor(3) as pool:
            for ready in pool.map(lambda c: c.start(), clients):
                assert ready["ok"]
            for c in clients:
                c.run("home_prepare")
            rooms = list(pool.map(lambda c: c.run("home_open", call_timeout_s=40), (first, second)))
        # Save JSON sorts dictionary keys. Make the unresolved room first after every reboot.
        if rooms[0]["code"] > rooms[1]["code"]:
            rooms.reverse()
            first, second = second, first
        before = buyer.run("home_reboot_state")["money"]
        buyer.run("home_join", code=rooms[0]["code"], call_timeout_s=40)
        first.run("home_pause_authority")
        unit1 = buyer.run("home_shop")
        pending = buyer.run("home_buy", iid=unit1["iid"], uid=unit1["uid"])
        first.run("home_forwarded", id=pending["id"])
        buyer.run("home_end")
        buyer.run("home_idle", allow_pending=True, call_timeout_s=40)
        buyer.run("home_join", code=rooms[1]["code"], call_timeout_s=40)
        unit2 = buyer.run("home_shop")
        approved = buyer.run("home_lost_ack", iid=unit2["iid"], uid=unit2["uid"], crash=True)
        state = buyer.run("home_reboot_state")
        assert set(state["pending"]) == {pending["id"], approved["id"]}, state
        buyer.proc.kill()
        assert buyer.proc.wait(timeout=8) != 0
        second.run("home_end")
        for attempt in range(2):
            restart = client("home_reboot")
            restart.save_dir = buyer.save_dir
            assert restart.start()["harbor_pass_unlocked"]
            until = time.monotonic() + 25
            while True:
                state = restart.run("home_reboot_state")
                if state["pending"] == [pending["id"]] and len(state["routes"]) == 1 and not state["recovery"]:
                    break
                assert time.monotonic() < until, state
                time.sleep(.2)
            if not attempt:
                assert state["welcomes"][:2] == ["home-" + r["code"] for r in rooms], state
            assert state["money"] == before - unit1["price"] - unit2["price"], state
            assert sum(p["meta"].get("stock_id") == unit2["uid"] for p in state["pockets"]) == 1, state
            restart.stop()
            assert restart.proc.returncode == 0
        print("PASS killed buyer, two-room recovery: unknown retained, closed approval delivered once across two boots", flush=True)
    finally:
        for c in reversed(clients):
            c.stop()
        for c in clients:
            assert not any("SCRIPT ERROR" in line or line.startswith("ERROR:") for line in c.logs), (c.role, c.logs[-20:])


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--godot")
    godot = parser.parse_args().godot or _find_godot_bin()
    _ensure_godot_class_cache(godot)
    server = TempWranglerServer()
    clients = []
    try:
        server.start()
        for name in ("host", "first", "second"):
            clients.append(Visitor(godot_bin=godot, role=name, harbor_url=server.base_url,
                                   player_name=name, home_name=name + "岛"))
        host, a, b = clients
        with ThreadPoolExecutor(3) as pool:
            for result in pool.map(lambda c: c.start(), clients):
                assert result["ok"] and result["harbor_pass_unlocked"]
            for c in clients:
                c.run("home_prepare")
            box = host.run("home_place_box")
            host.run("home_seed_indoor_box")
            host.run("home_seed_table")
            pocket_boxes = [(c, c.run("home_pocket_box")) for c in (host, a)]
            unclaimed = host.run("home_pocket_box", id="box_unclaimed")
            opened = host.run("home_open", call_timeout_s=32)
            verify_blobs(server.base_url, opened["hash"])
            print("PASS signed host + verified public blobs", flush=True)
            guests = list(pool.map(lambda c: c.run("home_join", code=opened["code"], call_timeout_s=32), (a, b)))
            for c in (a, b):
                c.wait(lambda s: s["temporary"] and s["fenced"] and s["name"] == "host岛")
            host.wait(lambda s: len(s["peers"]) == 2 and not s["fenced"])
            played = b.run("home_play_box")
            assert not played["rules"] and played["public_hash"] != box["source"]
            assert_private(server.base_url, box["source"])
            b.run("send_table_leave", table_id=played["table_id"])
            print("PASS unfamiliar play-only furniture, hydrated without rule source", flush=True)
            for owner, private in pocket_boxes:
                assert_private(server.base_url, private["source"])
                table = owner.run("open_harbor_table_pocket", box_id=private["id"])
                assert_private(server.base_url, private["source"])
                b.run("home_spectate", table_id=table["table_id"], box=private["id"])
                for c in (b, owner):
                    c.run("send_table_leave", table_id=table["table_id"])
            print("PASS host and guest pocket play-only, spectator redaction and 404", flush=True)
            verify_private_gifts(server, clients, pocket_boxes)
            assert not a.call("home_private")["ok"]
            a.run("home_illegal")
            a.wait(lambda s: any(r.get("code") == "forbidden" for r in s["receipts"]))
            for level in ("assist", "default", "full"):
                host.run("home_tier", fp=guests[0]["fp"], level=level)
                a.wait(lambda s: s["tier"] == level)
                if level == "assist":
                    a.run("home_private")
                if level == "default":
                    a.wait(lambda s: s["zone"] == "outdoors")
            a.run("home_private")
            a.run("home_locked_group", call_timeout_s=24)
            host.run("home_check_group")
            a.run("home_out")
            print("PASS locked surface blocks whole-group move, rotation, stow, sibling and place", flush=True)
            placed_out = a.run("home_outdoor_codecor_e2e", call_timeout_s=30)
            host.wait(lambda s: s["placement"].get("cx") == placed_out["cx"] and s["placement"].get("cz") == placed_out["cz"] and s["placement"].get("rot") == 90, pid=placed_out["pid"])
            b.wait(lambda s: s["placement"].get("cx") == placed_out["cx"] and s["placement"].get("cz") == placed_out["cz"] and s["placement"].get("rot") == 90, pid=placed_out["pid"])
            host.wait(lambda s: bool(s["placement"]), pid="visit_gift_chair")
            print("PASS outdoor full-tier co-decor UI (place/move) & harbor-gift protection", flush=True)
            # R2-1 & R2-3: Host & Guest A go indoors (home:main); Guest B opens outdoor tabletop on visit_game_desk;
            # Guest A returns outdoors -> receives table_list, previewing furn_desk_lamp blocks with surface_locked (0 material errors),
            # raw place/move onto empty slot rejected by RoomDO with occupied without ever mutating host's table!
            host.run("home_private")
            a.run("home_private")
            host.wait(lambda s: s["zone"] == "home:main")
            a.wait(lambda s: s["zone"] == "home:main")
            cz_play = b.run("home_play_box")
            a.run("home_out")
            a.wait(lambda s: s["zone"] == "outdoors")
            a.run("home_crosszone_table_guard_e2e", desk_cx=box["desk_cx"], desk_cz=box["desk_cz"],
                  empty_cx=box["empty_cx"], empty_cz=box["empty_cz"], move_pid=placed_out["pid"], call_timeout_s=24)
            host.run("home_check_desk_children")
            # P1-2: Host returns outdoors while Guest B's tabletop game on visit_game_desk is still live -> host local move/stow blocked!
            host.run("home_out")
            host.wait(lambda s: s["zone"] == "outdoors")
            host.run("home_host_local_inuse_guard_e2e")
            b.run("send_table_leave", table_id=cz_play["table_id"])
            print("PASS cross-zone tabletop zone sync, preview lock, RoomDO guard & host local in-use protection", flush=True)
            # P1-1: Host stays outdoors; Guest B (assist) & Guest A (full) enter home:main;
            # Guest B opens indoor floor 2x2 tabletop box -> Host gets cross-zone active_tables_by_zone;
            # Guest A tries to place 4x3 table with anchor outside box covering box -> rejected!
            host.run("home_tier", fp=guests[1]["fp"], level="assist")
            b.wait(lambda s: s["tier"] == "assist")
            b.run("home_private")
            a.run("home_private")
            b.wait(lambda s: s["zone"] == "home:main")
            a.wait(lambda s: s["zone"] == "home:main")
            in_play = b.run("home_play_indoor_box")
            host.run("home_host_has_active_indoor_table")
            a.run("home_reverse_host_guard_e2e", call_timeout_s=20)
            b.run("send_table_leave", table_id=in_play["table_id"])
            a.run("home_out")
            b.run("home_out")
            a.wait(lambda s: s["zone"] == "outdoors")
            b.wait(lambda s: s["zone"] == "outdoors")
            host.run("home_tier", fp=guests[1]["fp"], level="default")
            b.wait(lambda s: s["tier"] == "default")
            print("PASS cross-zone reverse-host 4x3 table over active 2x2 floor tabletop blocked", flush=True)
            host.run("home_drop_publish_echo", call_timeout_s=25)
            b.wait(lambda s: s["name"] == "晚到岛")
            print("PASS dropped publication echo, retry and confirmed root", flush=True)
            picked = a.run("home_ecology")
            host.wait(lambda s: s["fruit"] == 0, pid=picked["pid"])
            b.wait(lambda s: s["fruit"] == 0, pid=picked["pid"])
            a.run("home_board")
            b.wait(lambda s: any(n["text"] == "来访留念" for n in s["notes"]))
            print("PASS access, downgrade, author and bulletin", flush=True)
            unit = a.run("home_shop")
            b.run("home_shop")
            before = [c.run("home_state")["money"] for c in (a, b)]
            orders = list(pool.map(lambda c: c.call("home_buy", iid=unit["iid"], uid=unit["uid"]), (a, b)))
            assert all(o["ok"] for o in orders), orders
            after = [c.wait(lambda s: not s["pending"] and unit["iid"] not in s["stock"]) for c in (a, b)]
            assert sum(before) - sum(s["money"] for s in after) == unit["price"]
            assert sum(p["meta"].get("stock_id") == unit["uid"] for s in after for p in s["pockets"]) == 1
            print("PASS single unit, one charge and one delivery", flush=True)
            next_unit = a.run("home_shop")
            assert next_unit["uid"] != unit["uid"], "stale root restored a sold display"
            a.run("home_lost_ack", iid=next_unit["iid"], uid=next_unit["uid"])
            repaired = a.run("home_state")
            assert sum(p["meta"].get("stock_id") == next_unit["uid"] for p in repaired["pockets"]) == 1
            b.run("home_end")
            host.wait(lambda s: guests[1]["fp"] not in s["peers"] and s["manifest"] != opened["hash"])
            time.sleep(2.5)
            b.run("home_join", code=opened["code"], call_timeout_s=32)
            b.wait(lambda s: next_unit["iid"] not in s["stock"] and s["notes"] and s["fruit"] == 0, pid=picked["pid"])
            print("PASS lost ACK, rejoin and late snapshot", flush=True)
            late = b.run("home_play_box")
            b.run("send_table_leave", table_id=late["table_id"])
            assert_private(server.base_url, box["source"])
            print("PASS late guest opens play-only after snapshot rollover", flush=True)
            for c in (a, b):
                c.run("home_out")
            sale = b.run("home_sell")
            assert sale["price"] == sale["quote"] > 0
            b.run("home_clothes")
            b.wait(lambda s: s["zone"] == "outdoors")
            host.wait(lambda s: s["peers"][guests[1]["fp"]]["zone"] == "outdoors")
            host.run("home_grace")
            host.run("drop_tabletop_gift", box_id=unclaimed["id"], gx=-99999, gz=-99999)
            assert_private(server.base_url, unclaimed["source"])
            a.run("home_drop")
            a.wait(lambda s: s["escrow"] == 1 and len(s["drops"]) == 2)
            host.run("prepare_tidebridge_in_pocket")
            table = host.run("open_harbor_table_pocket")
            b.run("send_table_join", table_id=table["table_id"], role="player")
            last = a.run("home_shop")
            a.run("home_lost_ack", iid=last["iid"], uid=last["uid"], return_early=True)
            host.run("home_end")
            recovered = a.wait(lambda s: not s["mode"] and not s["pending"] and not s["escrow"]
                               and not s["recover"] and not s["connected"], timeout=40)
            assert sum(p["meta"].get("stock_id") == last["uid"] for p in recovered["pockets"]) == 1
            print("PASS clothing, sale and closed-room receipt recovery", flush=True)
            for c in (a, b):
                c.wait(lambda s: not s["mode"] and s["restored"] and not s["fenced"] and not s["escrow"])
            print("PASS host grace, tabletop, gift reconciliation and return")
            for c in (host, a):
                c.run("home_idle", call_timeout_s=40)
            host.run("home_finalized", box=unclaimed["id"])
            assert_private(server.base_url, unclaimed["source"])
            print("PASS closed room cleared host ledger and returned unclaimed play-only gift")
            reopened = host.run("home_open", call_timeout_s=32)
            a.run("home_join", code=reopened["code"], call_timeout_s=32)
            a.wait(lambda s: s["tier"] == "full")
            host.run("home_tier", fp=guests[0]["fp"], level="kick")
            a.wait(lambda s: not s["mode"] and s["restored"] and not s["fenced"])
            host.run("home_end")
            print("PASS remembered tier in a new room, kick and restore")
            for c in clients:
                bad_lines = [line for line in c.logs if "SCRIPT ERROR" in line or line.startswith("ERROR:")]
                assert not bad_lines, (c.role, bad_lines[:8])
        for c in clients:
            c.stop()
            assert c.proc.returncode == 0, (c.role, c.proc.returncode)
        clients.clear()
        verify_gift_crashes(godot, server)
        verify_recovery(godot, server)
    except Exception:
        for c in clients:
            print(c.role, "".join(c.logs[-24:]))
        raise
    finally:
        for c in clients:
            c.stop()
        server.stop()


if __name__ == "__main__":
    main()
