#!/usr/bin/env python3
"""MaiValley resident MCP server. stdio only, one bound identity per process."""
from __future__ import annotations

import json
import os
import sys
import threading
import time
import uuid
from pathlib import Path

from mai_valley_resident_sdk import MaiValleyResidentClient, MaiValleyResidentError

HERO = ("wear", "decorate", "set_light", "start_activity", "finish_activity", "cancel_activity", "walk", "eat_meal",
        "set_rest", "buy_display", "sell_pocket", "tend", "cast_line",
        "preview_renovation", "propose_renovation", "contribute_renovation")
MANAGER = ("order_display", "arrange_display")
STRING = {"type": "string", "minLength": 1}


def tool(name, description, properties=None, required=()):
    return {"name": name, "description": description, "inputSchema": {
        "type": "object", "properties": properties or {}, "additionalProperties": False,
        "required": list(required),
    }}


def tools_for(cid):
    verbs = ("edit_document", "talk") + (HERO if cid == "clover" else MANAGER)
    description = ("start_activity {kind: read/sit/rest/sleep/view/stroll/shop/decorate, uid?: 家具编号, room?: main家具厅/left服装间/right工具种子间, action_id?: 替换活动或换房时传当前编号}。买完直接传当前 action_id 和 kind:decorate，角色会自己出店回家。"
                   "finish_activity 自然收尾，cancel_activity 立即停止，均需 {action_id}。"
                   "walk 用 {destination: shore/fishing_spot/manager/home/shop/plaza/dock}、{pid} 或 {cx,cz}。"
                   "找不到鱼影时先到岸边。步行和 cast_line {cx,cz} 返回 action_id，用 wait_action 等结果。摘果、农务、拾取用 tend {pid}。取木和采矿先 walk {pid}，到达后 tend {pid,task}，task 取 targets 的 chop_tree 或 hit_rock。每次敲一下，产物自动入包，tool_ready 为假时先去右间买简陋斧头。eat_meal / sell_pocket {slot,item} 传观察原值，"
                   "指定床用 start_activity {kind:rest/sleep,room,uid}，到床后路线完成，set_rest {mode:awake} 起身。原地 set_rest {mode:sleep/rest/awake}，家中开关灯 set_light {room,uid,on:布尔值}，在对应房间 buy_display {item_id,stock_id}，出售在家具厅。"
                   "wear {slot,item} 穿上背包衣物，或 {part,garment_id,dye} 换上 wardrobe 中的衣物，空编号脱下。"
                   "start_activity {kind:decorate,room} 回家，等到 decorate 后按 layout 布置。decorate {room,kind:place,source:pocket/storage,slot,item,x2,z2,rot}，"
                   "move 改传 uid 和坐标角度，stow 只需 room,kind,uid。角度用 0/90/180/270。"
                   "住宅改建：preview_renovation {blueprint?,style_family?,locks?,seed?,count?,preferred_origin?} 只读预览报价与冲突（不动资金）；"
                   "propose_renovation {blueprint,title,note?,draft_id?,preferred_origin?} 提交或修改免费改建草案交玩家审核；"
                   "contribute_renovation {bells?,item_id?,qty?} 仅在玩家已立项筹备期自愿投入资金或未锁定材料。"
                   if cid == "clover" else
                   "order_display {item_id,quantity}，arrange_display {department,slot,expected_uid,stock_id}。")
    result = [
        tool("observe", "连接角色并观察当前生活。首次观察含离开期间的经历。已有活动可直接接续。"),
        tool("look", "按需看一眼角色周围的游戏画面。返回 PNG 和人物、家具编号的像素位置，原点在左上。"),
        tool("shop", "查看真实库存、价格、在途商品和管理者可用的陈列位置。"),
        tool("act", description + "当 can_talk 为真，talk {text} 和身边的另一位常住角色说话，最多100字。通过 observe.conversation 看回复，reply_emote 是符号，reply 是管理者的服务台词。edit_document {text,revision} 更新自己的角色文档。重试同一请求沿用 request_id。",
             {"verb": {"type": "string", "enum": list(verbs)}, "args": {"type": "object"},
              "request_id": STRING}, ("verb", "args")),
        tool("release", "释放控制权。由本地生活继续当前活动。"),
    ]
    if cid == "clover":
        result.append(tool("try_on", "在服装间按 offers 试穿，返回三视图，不消费。",
                           {"item_id": STRING, "stock_id": STRING}, ("item_id", "stock_id")))
        result.append(tool("wait_action", "等到活动结束或进入指定阶段。超时返回当前进度，活动继续。",
                           {"action_id": STRING, "phase": STRING,
                            "seconds": {"type": "integer", "minimum": 0, "maximum": 60, "default": 15}},
                           ("action_id",)))
    return {t["name"]: t for t in result}


def error(reason, **extra):
    return {"ok": False, "reason": reason, **extra}


class Resident:
    def __init__(self):
        self.cid = os.environ.get("MAIVALLEY_RESIDENT", "clover")
        if self.cid not in ("clover", "starter_uchi"):
            raise SystemExit("MAIVALLEY_RESIDENT must be clover or starter_uchi")
        self.tools = tools_for(self.cid)
        self.lock = threading.RLock()
        self.client = None
        self.recap = None
        self.stop = threading.Event()
        self.worker = threading.Thread(target=self.heartbeat, daemon=True)
        self.worker.start()

    def disconnect(self):
        if self.client:
            self.client.close()
            self.client = None

    def heartbeat(self):
        while not self.stop.wait(3):
            with self.lock:
                if self.client:
                    try:
                        if not self.client.heartbeat().get("ok"):
                            self.disconnect()
                        else:
                            self.client.pending_notifications.clear()
                    except (OSError, MaiValleyResidentError, ValueError):
                        self.disconnect()

    def connect(self):
        path = os.environ.get("MAIVALLEY_TOKEN_FILE")
        token = Path(path).expanduser().read_text().strip() if path else os.environ.get("MAIVALLEY_TOKEN", "").strip()
        if not token:
            return error("missing_token")
        client = MaiValleyResidentClient(port=int(os.environ.get("MAIVALLEY_PORT", "19780")), timeout=4)
        try:
            auth = client.authenticate(token, char_id=self.cid, lease_ttl_ms=12000)
            if not auth.get("ok"):
                return error(auth.get("reason", "authentication_failed"))
            if client.char_id != self.cid:
                return error("identity_mismatch")
            self.recap = auth.get("offline_summary", {}).get("isle_recap")
            self.client = client
        finally:
            if self.client is not client:
                client.close()
        return None

    def release(self):
        with self.lock:
            try:
                return self.client.release() if self.client else {"ok": True, "released": False}
            except (OSError, MaiValleyResidentError, ValueError):
                return error("connection_lost")
            finally:
                self.disconnect()

    def read(self, name):
        if name == "look":
            return self.client.look()
        obs = self.client.observe()
        world = obs.get("isle", {})
        if "scene" not in world:
            return error("isle_not_ready")
        if name == "shop":
            return {"ok": True, **{k: world[k] for k in ("displays", "prices", "inbound", "shop", "names", "sales_rooms") if k in world}}
        view = {"ok": True, "char_id": self.cid, **world["scene"]}
        for key in ("name", "role", "region", "document", "wallet", "targets", "fishing_spots", "fishing_state", "renovation"):
            if key in world:
                view[key] = world[key]
        if self.recap is not None:
            view["recap"] = self.recap
            self.recap = None
        view["recent"] = [{k: f[k] for k in ("id", "stamp", "kind", "summary")} for f in world["journal"][:5]]
        return view

    def call(self, name, args):
        if name == "release":
            return self.release()
        request = args.get("request_id") or uuid.uuid4().hex
        with self.lock:
            # A lost acknowledgement may hide a completed purchase. Never retry a write here.
            sent = False
            for attempt in range(2):
                try:
                    if self.client is None:
                        failure = self.connect()
                        if failure:
                            return failure
                    if name == "act":
                        sent = True
                        return self.client.action_submit(args["verb"], args["args"], request_id=request)
                    if name == "wait_action":
                        return self.client.activity()
                    if name == "try_on":
                        return self.client.try_on(**args)
                    return self.read(name)
                except MaiValleyResidentError as exc:
                    self.disconnect()
                    reason = exc.data.get("reason") if isinstance(exc.data, dict) else None
                    return error(reason or "gateway_error", request_id=request)
                except (OSError, ValueError, OverflowError):
                    self.disconnect()
                    if sent:
                        return error("outcome_unknown", request_id=request)
                    if attempt:
                        return error("check_game_port_and_token_file")

    def wait(self, args, cancel, result, session):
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
            with self.lock:
                if session is not self.client:
                    return error("session_ended")
                result = self.call("wait_action", args)
        return result


def valid(schema, args):
    if not isinstance(args, dict) or not set(schema["required"]) <= args.keys() <= schema["properties"].keys():
        return False
    for key, value in args.items():
        field = schema["properties"][key]
        if field["type"] == "string" and (not isinstance(value, str) or not value or value not in field.get("enum", [value])):
            return False
        if field["type"] == "integer" and (type(value) is not int or not field["minimum"] <= value <= field["maximum"]):
            return False
        if field["type"] == "object" and not isinstance(value, dict):
            return False
    return True


def main():
    resident = Resident()
    write_lock = threading.Lock()
    waits = {}

    def send(rid, **payload):
        with write_lock:
            print(json.dumps({"jsonrpc": "2.0", "id": rid, **payload}, ensure_ascii=False), flush=True)

    def answer(rid, result):
        png = result.pop("data", None) if result.get("mimeType") == "image/png" else None
        content = [{"type": "text", "text": json.dumps(result, ensure_ascii=False)}]
        if png:
            content.append({"type": "image", "mimeType": "image/png", "data": png})
        send(rid, result={"content": content, "isError": not result["ok"]})

    def wait_action(rid, args, cancel, initial, session):
        try:
            result = resident.wait(args, cancel, initial, session)
        finally:
            waits.pop(rid, None)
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
            method, params = msg["method"], msg.get("params", {})
            if "id" not in msg:
                if method == "notifications/cancelled" and isinstance(params, dict):
                    target = params.get("requestId")
                    if isinstance(target, (str, int)):
                        pending = waits.get(target)
                        if pending:
                            pending.set()
                continue
            rid = msg["id"]
            if not isinstance(rid, (str, int)) or not isinstance(params, dict):
                send(None, error={"code": -32600, "message": "Invalid Request"})
            elif method == "initialize":
                version = params.get("protocolVersion")
                send(rid, result={"protocolVersion": version if version in ("2024-11-05", "2025-03-26", "2025-06-18", "2025-11-25") else "2025-11-25",
                                  "capabilities": {"tools": {}}, "serverInfo": {"name": "maivalley", "version": "1.3.0"}})
            elif method == "ping":
                send(rid, result={})
            elif method == "tools/list":
                send(rid, result={"tools": list(resident.tools.values())})
            elif method == "tools/call":
                name, args = params.get("name"), params.get("arguments", {})
                if not isinstance(name, str) or name not in resident.tools or not valid(resident.tools[name]["inputSchema"], args):
                    send(rid, error={"code": -32602, "message": "Invalid tool or arguments"})
                elif name == "wait_action":
                    if waits:
                        answer(rid, error("wait_in_progress"))
                        continue
                    # Acquire in input order so a pending wait cannot reclaim a released lease.
                    with resident.lock:
                        initial = resident.call(name, args)
                        session = resident.client
                    waits[rid] = threading.Event()
                    params = (rid, args, waits[rid], initial, session)
                    threading.Thread(target=wait_action, args=params, daemon=True).start()
                else:
                    answer(rid, resident.call(name, args))
            else:
                send(rid, error={"code": -32601, "message": "Method not found"})
    finally:
        resident.stop.set()
        for cancel in list(waits.values()):
            cancel.set()
        resident.release()
        resident.worker.join()


if __name__ == "__main__":
    main()
