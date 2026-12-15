"""Unit tests for the companion (hermes_push.py and the plugin's single-instance lock).

No Hermes is imported or run: a fake gateway answers the companion's calls over a local
WebSocket, and Windows' msvcrt is a stand-in. Run from the repo root:

    PYTHONPATH=<a folder with websockets> python3 -m unittest discover -s server/hermes-push/tests

PyJWT (used only to sign APNs requests) is replaced by an empty module when it is not installed.
"""
from __future__ import annotations

import asyncio
import importlib.util
import json
import logging
import os
import sys
import tempfile
import types
import unittest
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent
os.environ.setdefault("HERMES_PUSH_GATEWAY_URL", "http://127.0.0.1:9")
if "jwt" not in sys.modules:
    try:
        import jwt  # noqa: F401
    except ImportError:
        sys.modules["jwt"] = types.ModuleType("jwt")
sys.path.insert(0, str(ROOT))
import hermes_push  # noqa: E402
import websockets  # noqa: E402


def load_plugin():
    """The plugin's __init__.py as a module of its own (its folder name has a hyphen)."""
    spec = importlib.util.spec_from_file_location("vory_push_plugin", ROOT / "plugin" / "vory-push" / "__init__.py")
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


class FakeGateway:
    """Answers every call with an empty result, client.capabilities as told: "ok", "unknown"
    (JSON-RPC -32601), "unknown-text" (an error whose message says so, with no code) or "fail"."""

    def __init__(self, capabilities: str) -> None:
        self.capabilities = capabilities
        self.calls: list[str] = []

    async def handler(self, ws) -> None:
        async for raw in ws:
            msg = json.loads(raw)
            self.calls.append(msg["method"])
            if msg["method"] == "client.capabilities" and self.capabilities != "ok":
                err = {"unknown": {"code": -32601, "message": "Method not found"},
                       "unknown-text": {"message": "unknown method: client.capabilities"},
                       "fail": {"code": -32000, "message": "boom"}}[self.capabilities]
                await ws.send(json.dumps({"jsonrpc": "2.0", "id": msg["id"], "error": err}))
            else:
                await ws.send(json.dumps({"jsonrpc": "2.0", "id": msg["id"], "result": {}}))


class CapabilitiesTests(unittest.IsolatedAsyncioTestCase):
    """#400: an older Hermes answers client.capabilities with "unknown method". The relay goes on
    without it, says once what is missing, and tells the app; any other failure still fails."""

    async def connect(self, capabilities: str):
        fake = FakeGateway(capabilities)
        server = await websockets.serve(fake.handler, "127.0.0.1", 0)
        port = server.sockets[0].getsockname()[1]
        gw = hermes_push.Gateway()
        gw._ws_for = lambda url: (f"ws://127.0.0.1:{port}/api/ws", "test")
        self.addAsyncCleanup(self.close, server, gw)
        return gw, fake

    async def close(self, server, gw) -> None:
        if gw.ws is not None:
            await gw.ws.close()
        server.close()
        await server.wait_closed()

    async def test_a_gateway_that_takes_it(self) -> None:
        gw, fake = await self.connect("ok")
        await gw.connect()
        self.assertTrue(gw.server_requests)
        self.assertEqual(fake.calls, ["client.capabilities"])
        # The connection goes on working.
        self.assertEqual(await gw.call("session.list"), {})

    async def test_an_older_gateway_is_not_fatal_and_says_so_once(self) -> None:
        for answer in ("unknown", "unknown-text"):
            with self.subTest(answer=answer):
                gw, _ = await self.connect(answer)
                with self.assertLogs("hermes-push", level="WARNING") as logs:
                    await gw.connect()
                self.assertIs(gw.server_requests, False)
                self.assertEqual(len(logs.records), 1)
                self.assertIn("Update Hermes", logs.output[0])
                self.assertEqual(await gw.call("session.list"), {})

    async def test_the_hint_is_not_repeated_on_a_reconnect(self) -> None:
        gw, _ = await self.connect("unknown")
        with self.assertLogs("hermes-push", level="WARNING"):
            await gw.connect()
        await gw.ws.close()
        logger = logging.getLogger("hermes-push")
        seen: list[logging.LogRecord] = []
        handler = logging.Handler()
        handler.emit = seen.append
        logger.addHandler(handler)
        try:
            await gw.connect()
        finally:
            logger.removeHandler(handler)
        self.assertEqual([r for r in seen if r.levelno >= logging.WARNING], [])

    async def test_any_other_failure_still_fails(self) -> None:
        gw, _ = await self.connect("fail")
        with self.assertRaises(hermes_push.RPCError) as caught:
            await gw.connect()
        self.assertEqual(caught.exception.code, -32000)

    def test_the_status_tells_the_app(self) -> None:
        with tempfile.TemporaryDirectory() as d:
            status = Path(d) / "status.json"
            old = hermes_push.status_path
            hermes_push.status_path = lambda: status
            try:
                relay = hermes_push.Relay.__new__(hermes_push.Relay)
                relay.gw = types.SimpleNamespace(server_requests=False)
                relay.last_test, relay.last_la = {}, {}
                relay._status(connected=True)
            finally:
                hermes_push.status_path = old
            written = json.loads(status.read_text())
        self.assertIs(written["server_requests"], False)
        self.assertEqual(written["version"], hermes_push.VERSION)


class FakeMsvcrt(types.ModuleType):
    """Windows' msvcrt, as far as the lock goes: one holder per file, LK_NBLCK raising OSError
    while another handle holds it."""
    LK_NBLCK, LK_UNLCK = 2, 0

    def __init__(self) -> None:
        super().__init__("msvcrt")
        self.held: dict[str, int] = {}

    def locking(self, fd: int, mode: int, nbytes: int) -> None:
        path = str(os.fstat(fd).st_ino)  # one file, whichever handle
        if mode == self.LK_NBLCK:
            if self.held.get(path, fd) != fd:
                raise OSError(36, "Resource deadlock avoided")
            self.held[path] = fd
        elif mode == self.LK_UNLCK and self.held.get(path) == fd:
            del self.held[path]


class SingleInstanceTests(unittest.TestCase):
    """#403: on Windows, which has no fcntl, the relay's lock is msvcrt's, so the dashboard and the
    gateway do not both run a relay (every push arrived twice)."""

    def setUp(self) -> None:
        self.saved = {k: sys.modules.get(k) for k in ("fcntl", "msvcrt")}
        sys.modules["fcntl"] = None  # import fcntl raises ImportError
        self.msvcrt = FakeMsvcrt()
        sys.modules["msvcrt"] = self.msvcrt
        self.plugin = load_plugin()
        self.dir = tempfile.TemporaryDirectory()
        self.path = Path(self.dir.name) / "relay.lock"

    def tearDown(self) -> None:
        for k, v in self.saved.items():
            if v is None:
                sys.modules.pop(k, None)
            else:
                sys.modules[k] = v
        self.dir.cleanup()

    def test_one_holder_at_a_time_without_fcntl(self) -> None:
        first, second = open(self.path, "w"), open(self.path, "w")
        try:
            self.assertTrue(self.plugin._try_lock(first), "the first relay did not get the lock")
            self.assertFalse(self.plugin._try_lock(second), "a second relay got the lock too")
            self.msvcrt.locking(first.fileno(), FakeMsvcrt.LK_UNLCK, 1)
            self.assertTrue(self.plugin._try_lock(second), "the lock was not free once its holder let go")
        finally:
            first.close(); second.close()

    def test_the_claim_takes_the_lock_through_msvcrt(self) -> None:
        hp = types.SimpleNamespace(status_path=lambda: self.path.with_name("status.json"))
        self.assertTrue(self.plugin._claim_single_instance(hp))
        self.assertEqual(len(self.msvcrt.held), 1)

    def test_with_neither_lock_the_relay_runs(self) -> None:
        sys.modules["msvcrt"] = None
        with open(self.path, "w") as h:
            self.assertTrue(self.plugin._try_lock(h))


class ScriptedGateway:
    """`call` returns the next scripted result, or raises it when it is an exception."""

    def __init__(self, script) -> None:
        self.script = list(script)
        self.calls: list[tuple] = []

    async def call(self, method, params=None, timeout=60):
        self.calls.append((method, params))
        item = self.script.pop(0)
        if isinstance(item, BaseException):
            raise item
        return item


class MessageNoticeTests(unittest.IsolatedAsyncioTestCase):
    """A new Hermes message notifies Vory when it is a response or a scheduled brief, and a
    message that was already there when the companion started does not."""

    def setUp(self) -> None:
        hermes_push.Relay._bot_chat_pushed = {}
        hermes_push.Relay._turn_pushed_at = {}
        hermes_push.Relay._finish_pushed = {}
        hermes_push.Relay._bot_chat_check_at = 0.0
        self.relay = hermes_push.Relay()
        self.relay.labels = {"default": "Ada"}
        self.pushes: list[dict] = []

        def push_all(kind, title, body, meta, collapse=None, **_kw):
            self.pushes.append({"kind": kind, "title": title, "body": body, "meta": meta, "collapse": collapse})
            return 1

        self.relay.push_all = push_all

    def test_only_a_response_or_a_scheduled_brief_is_news(self) -> None:
        reply = [{"role": "user", "text": "What did I miss?"}, {"role": "assistant", "text": "Two things."}]
        self.assertEqual(hermes_push.message_notice(reply), {"kind": "turn", "text": "Two things."})
        self.assertIsNone(hermes_push.message_notice([{"role": "user", "text": "What did I miss?"}]))
        self.assertIsNone(hermes_push.message_notice([{"role": "assistant", "text": "   "}]))
        brief = [{"role": "user", "text": '[Cronjob "Morning brief" output — scheduled job, not the user.]'},
                 {"role": "assistant", "text": "Overnight: all clear."}]
        self.assertEqual(hermes_push.message_notice(brief)["kind"], "cron")
        self.assertEqual(hermes_push.message_notice(brief)["job"], "Morning brief")
        self.assertEqual(hermes_push.message_notice(reply, source="cron")["job"], "Scheduled")

    def test_the_first_inbox_look_is_a_baseline(self) -> None:
        done = {"session_id": "s1", "running": False, "unread": True}
        fresh, settled = hermes_push.inbox_fresh([done, {"session_id": "s2", "running": True}], None)
        self.assertEqual(fresh, [])
        self.assertEqual(settled, {"s1"})
        fresh, settled = hermes_push.inbox_fresh(
            [done, {"session_id": "s2", "running": False, "unread": True},
             {"session_id": "s3", "running": False, "unread": False}], settled)
        self.assertEqual([i["session_id"] for i in fresh], ["s2"])

    def test_messages_page_is_read_from_data_or_messages(self) -> None:
        self.relay.gw = types.SimpleNamespace(_http=lambda method, path: {"data": [
            {"role": "user", "content": "hi"},
            {"role": "assistant", "content": [{"type": "text", "text": "hello"}]},
            {"role": "tool", "content": "nope"},
        ]})
        self.assertEqual(self.relay._messages("s", "default", 6),
                         [{"role": "user", "text": "hi"}, {"role": "assistant", "text": "hello"}])

    async def test_a_finished_brief_pushes_once_and_history_does_not(self) -> None:
        brief = {"session_id": "run-1", "job_id": "morning-brief", "job_name": "Morning brief",
                 "preview": "Overnight: all clear.", "unread": True, "running": False}
        self.relay.gw = ScriptedGateway([{"items": [brief]}, {"items": [brief]}, {"items": [brief, {**brief, "session_id": "run-2", "preview": "Three PRs."}]}])
        self.assertEqual(await self.relay.check_inbox(), 0)
        self.relay._inbox_check_at = 0
        self.assertEqual(await self.relay.check_inbox(), 0)
        self.relay._inbox_check_at = 0
        self.assertEqual(await self.relay.check_inbox(), 1)
        self.assertEqual(self.pushes[0]["kind"], "cron")
        self.assertEqual(self.pushes[0]["title"], "Ada · Morning brief")
        self.assertEqual(self.pushes[0]["body"], "Three PRs.")
        self.assertEqual(self.pushes[0]["meta"]["session_id"], "run-2")

    async def test_a_brief_still_running_pushes_when_it_finishes(self) -> None:
        running = {"session_id": "run-9", "job_name": "Evening digest", "preview": "", "unread": True, "running": True}
        self.relay.gw = ScriptedGateway([
            {"items": [running]},
            {"items": [{**running, "running": False, "preview": "Markets closed flat."}]},
        ])
        self.assertEqual(await self.relay.check_inbox(), 0)
        self.relay._inbox_check_at = 0
        self.assertEqual(await self.relay.check_inbox(), 1)
        self.assertEqual(self.pushes[0]["title"], "Ada · Evening digest")
        self.assertIn("Markets closed flat.", self.pushes[0]["body"])

    async def test_a_brief_already_announced_from_the_turn_is_not_pushed_again(self) -> None:
        self.relay._mark_pushed("run-1", "Overnight:\n\nall clear.")
        self.relay._inbox_settled["default"] = set()
        self.relay.gw = ScriptedGateway([{"items": [
            {"session_id": "run-1", "job_name": "Morning brief", "preview": "Overnight: all clear.", "unread": True, "running": False},
        ]}])
        self.assertEqual(await self.relay.check_inbox(), 0)
        self.assertEqual(self.pushes, [])

    async def test_an_older_hermes_without_an_inbox_is_left_alone(self) -> None:
        self.relay.gw = ScriptedGateway([hermes_push.RPCError(-32601, "Method not found")])
        self.assertEqual(await self.relay.check_inbox(), 0)
        self.assertTrue(self.relay._inbox_unsupported)
        self.relay._inbox_check_at = 0
        self.assertEqual(await self.relay.check_inbox(), 0)
        self.assertEqual(len(self.relay.gw.calls), 1)

    async def test_a_bot_chat_response_pushes_and_the_history_does_not(self) -> None:
        def profiles(count):
            return {"profiles": [{"name": "default", "canonical_session": {"id": "bot", "resolved_id": "bot", "message_count": count}}]}

        seen = {"n": 0}

        def messages(stored, profile, limit):
            seen["n"] += 1
            if seen["n"] == 1:
                return [{"role": "assistant", "text": "earlier"}]
            return [{"role": "user", "text": "ping"}, {"role": "assistant", "text": "pong"}]

        self.relay._messages = messages
        script = [profiles(2), profiles(2), profiles(3)]
        self.relay.gw = ScriptedGateway(script)
        self.assertEqual(await self.relay.check_bot_chats(), 0)
        self.relay._bot_chat_check_at = 0
        self.assertEqual(await self.relay.check_bot_chats(), 0)
        self.relay._bot_chat_check_at = 0
        self.assertEqual(await self.relay.check_bot_chats(), 1)
        self.assertEqual(self.pushes[0]["kind"], "turn")
        self.assertEqual(self.pushes[0]["title"], "Ada")
        self.assertIn("pong", self.pushes[0]["body"])

    async def test_a_reply_in_a_chat_that_is_not_open_pushes_when_it_lands(self) -> None:
        pages = [
            {"sessions": [{"id": "chat-1", "title": "Logs", "message_count": 4, "source": "gui"}]},
            {"sessions": [{"id": "chat-1", "title": "Logs", "message_count": 4, "source": "gui"}]},
            {"sessions": [{"id": "chat-1", "title": "Logs", "message_count": 6, "source": "gui"}]},
        ]
        self.relay.gw = ScriptedGateway(pages)
        seen = {"n": 0}

        def messages(stored, profile, limit):
            seen["n"] += 1
            if seen["n"] == 1:
                return [{"role": "assistant", "text": "earlier"}]
            return [{"role": "user", "text": "Anything new?"}, {"role": "assistant", "text": "Disk is at 94%."}]

        self.relay._messages = messages
        self.assertEqual(await self.relay.check_recent_replies(), 0)
        self.relay._reply_check_at = 0
        self.assertEqual(await self.relay.check_recent_replies(), 0)
        self.relay._reply_check_at = 0
        self.assertEqual(await self.relay.check_recent_replies(), 1)
        self.assertEqual(self.pushes[0]["meta"]["session_id"], "chat-1")
        self.assertIn("Disk is at 94%.", self.pushes[0]["body"])

    async def test_a_scheduled_run_that_appears_already_finished_pushes(self) -> None:
        self.relay.gw = ScriptedGateway([
            {"sessions": []},
            {"sessions": [{"id": "cron_brief_1", "title": "Morning brief", "message_count": 2, "source": "cron"}]},
        ])
        self.relay._messages = lambda stored, profile, limit: [
            {"role": "user", "text": "Write the morning brief."}, {"role": "assistant", "text": "Here it is."},
        ]
        self.assertEqual(await self.relay.check_recent_replies(), 0)
        self.relay._reply_check_at = 0
        self.assertEqual(await self.relay.check_recent_replies(), 1)
        self.assertEqual(self.pushes[0]["kind"], "cron")
        self.assertEqual(self.pushes[0]["title"], "Ada · Morning brief")
        self.assertIn("Here it is.", self.pushes[0]["body"])

    async def test_a_running_turn_waits_until_it_finishes(self) -> None:
        self.relay.gw = ScriptedGateway([
            {"sessions": [{"id": "chat-2", "title": "Ship", "message_count": 1, "source": "gui"}]},
            {"sessions": [{"id": "chat-2", "title": "Ship", "message_count": 3, "source": "gui"}]},
        ])
        self.relay._messages = lambda stored, profile, limit: [
            {"role": "user", "text": "ship it"}, {"role": "assistant", "text": "Shipped."},
        ]
        self.relay._live_running = {"chat-2"}
        self.assertEqual(await self.relay.check_recent_replies(), 0)
        self.relay._live_running = set()
        self.relay._reply_check_at = 0
        self.assertEqual(await self.relay.check_recent_replies(), 1)
        self.assertIn("Shipped.", self.pushes[0]["body"])


if __name__ == "__main__":
    unittest.main()
