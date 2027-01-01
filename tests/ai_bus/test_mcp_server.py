import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest

from tools.ai_bus.bus import Bus
from tools.ai_bus.mcp_server import Adapter, BY_NAME, LEGACY, MODERN, VERSION_KEY, config

ROOT = Path(__file__).resolve().parents[2]
SCRIPT = ROOT / "tools" / "ai_bus" / "mcp_server.py"


class AdapterTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.path = Path(self.temp.name) / "bus.sqlite3"
        self.bus = Bus(self.path)
        self.adapter = Adapter(self.bus, "multitool-01")
        self.adapter.handle({"jsonrpc": "2.0", "id": 0, "method": "initialize",
                             "params": {"protocolVersion": LEGACY[0]}})

    def tearDown(self):
        self.bus.close()
        self.temp.cleanup()

    def request(self, method, params=None):
        return self.adapter.handle({"jsonrpc": "2.0", "id": "test", "method": method,
                                    "params": params or {}})

    def call(self, name, args=None, error=False):
        result = self.request("tools/call", {"name": name, "arguments": args or {}})["result"]
        self.assertEqual(result["isError"], error, result)
        value = result["content"][0]["text"]
        return value if error else json.loads(value)

    def test_registration_and_cli_handoff(self):
        self.assertEqual(self.call("bus_whoami")["agent"], "multitool-01")
        self.call("bus_join", {"role": "DeepSeek; review"})
        task = self.call("bus_add", {"title": "Проверка", "scopes": ["cpp/web"]})["id"]
        self.call("bus_claim", {"task": task})
        self.call("bus_extend", {"task": task, "scopes": ["docs"]})
        self.call("bus_heartbeat", {"task": task})
        self.call("bus_message", {"to": "codex-01", "text": "Готово", "task": task})
        self.call("bus_handoff", {"task": task, "to": "codex-01", "summary": "Проверь"})
        cli = subprocess.run([sys.executable, "-m", "tools.ai_bus", "--db", str(self.path),
                              "--agent", "codex-01", "claim", str(task)],
                             cwd=ROOT, capture_output=True, encoding="utf-8")
        self.assertEqual(cli.returncode, 0, cli.stderr)
        self.assertEqual(json.loads(cli.stdout)["owner"], "codex-01")
        self.bus.transition("codex-01", task, "done", "Fixed", "Tested")
        self.assertEqual(self.call("bus_show", {"task": task})["state"], "done")
        self.assertTrue(any(x["id"] == "multitool-01" for x in self.call("bus_agents")))

    def test_scope_and_identity_cannot_be_bypassed(self):
        task = self.bus.create("maintainer", "Desktop", "", ["src"])["id"]
        self.bus.claim("codex-01", task)
        other = self.call("bus_add", {"title": "Other", "scopes": ["src/main"]})["id"]
        self.assertIn("conflicts", self.call("bus_claim", {"task": other}, error=True))
        self.assertIn("Unknown arguments", self.call("bus_claim", {"task": other, "actor": "codex-01"}, error=True))
        self.assertIn("not actively owned", self.call("bus_done", {"task": task, "summary": "No", "checks": "No"}, error=True))
        self.assertEqual(self.request("tools/call", {"name": "bus_requeue", "arguments": {}})["error"]["code"], -32602)
        self.assertEqual(self.bus.task(self.bus.row(task))["owner"], "codex-01")

    def test_done_and_block_through_mcp(self):
        first = self.call("bus_add", {"title": "First", "scopes": ["docs"]})["id"]
        self.call("bus_claim", {"task": first})
        self.assertIn("checks", self.call("bus_done", {"task": first, "summary": "done"}, error=True))
        self.assertEqual(self.call("bus_done", {"task": first, "summary": "done", "checks": "Verified"})["state"], "done")
        second = self.call("bus_add", {"title": "Second", "scopes": ["docs"], "dependencies": [first]})["id"]
        self.call("bus_claim", {"task": second})
        self.assertEqual(self.call("bus_block", {"task": second, "summary": "Waiting for user"})["state"], "blocked")

    def test_config_generation_does_not_create_database(self):
        unused = Path(self.temp.name) / "unused" / "new.sqlite3"
        proc = subprocess.run([sys.executable, str(SCRIPT), "--repo", str(ROOT), "--db", str(unused),
                               "--agent", "multitool-gigachat", "--print-config"],
                              capture_output=True, timeout=15)
        self.assertEqual(proc.returncode, 0, proc.stderr)
        entry = json.loads(proc.stdout)["mcpServers"]["g134office-ai-bus"]
        actual_db = Path(entry["args"][entry["args"].index("--db") + 1])
        self.assertEqual(actual_db.resolve(), unused.resolve())
        self.assertIn("multitool-gigachat", entry["args"])
        self.assertFalse(unused.parent.exists())

    def test_tool_validation(self):
        self.assertIn("integer", self.call("bus_claim", {"task": True}, error=True))
        self.assertIn("Missing", self.call("bus_add", {"title": "Oops"}, error=True))
        self.assertIn("array", self.call("bus_add", {"title": "Oops", "scopes": []}, error=True))
        self.assertIn("repository-relative", self.call("bus_add", {"title": "Oops", "scopes": ["../outside"]}, error=True))
        self.assertEqual(self.bus.status(), [])

    def test_event_cursor_and_addressed_messages(self):
        self.bus.message("grok-01", "multitool-01", "first")
        self.bus.message("grok-01", "claude-01", "not for multitool")
        self.bus.message("grok-01", None, "broadcast")
        data = self.call("bus_events", {"limit": 1})
        self.assertEqual(data["events"][0]["detail"]["text"], "first")
        rest = self.call("bus_events", {"after": data["next_after"]})
        self.assertEqual([x["detail"]["text"] for x in rest["events"]], ["broadcast"])

    def test_legacy_and_modern_protocol(self):
        adapter = Adapter(self.bus, "multitool-02")
        for version in LEGACY:
            req = {"jsonrpc": "2.0", "id": 1, "method": "initialize", "params": {"protocolVersion": version}}
            self.assertEqual(adapter.handle(req)["result"]["protocolVersion"], version)
        self.assertIsNone(adapter.handle({"jsonrpc": "2.0", "method": "notifications/initialized"}))
        found = self.request("server/discover", {"_meta": {VERSION_KEY: MODERN}})["result"]
        self.assertIn(MODERN, found["supportedVersions"])
        modern = self.request("tools/list", {"_meta": {VERSION_KEY: MODERN}})["result"]
        self.assertEqual(modern["resultType"], "complete")
        self.assertEqual({x["name"] for x in modern["tools"]}, set(BY_NAME))
        unsupported = self.request("tools/list", {"_meta": {VERSION_KEY: "2099-01-01"}})
        self.assertEqual(unsupported["error"]["code"], -32022)
        self.assertEqual(self.request("unknown/method")["error"]["code"], -32601)

    def test_config_uses_explicit_python_and_fixed_agent(self):
        entry = config(ROOT, "multitool-02", self.path)["mcpServers"]["g134office-ai-bus"]
        self.assertEqual(entry["command"], sys.executable)
        self.assertTrue(Path(entry["args"][0]).is_absolute())
        self.assertIn("multitool-02", entry["args"])
        self.assertIn(str(self.path), entry["args"])

    def test_real_stdio_process(self):
        messages = [
            {"jsonrpc": "2.0", "id": 1, "method": "initialize", "params": {"protocolVersion": LEGACY[0]}},
            {"jsonrpc": "2.0", "method": "notifications/initialized"},
            {"jsonrpc": "2.0", "id": 2, "method": "tools/list"},
            {"jsonrpc": "2.0", "id": 3, "method": "tools/call",
             "params": {"name": "bus_join", "arguments": {"role": "Мультитул"}}},
            {"jsonrpc": "2.0", "id": 4, "method": "tools/call",
             "params": {"name": "bus_add", "arguments": {"title": "Тест", "scopes": ["cpp"]}}},
        ]
        payload = b"bad-json\n" + b"".join((json.dumps(x, ensure_ascii=False) + "\n").encode() for x in messages)
        proc = subprocess.run([sys.executable, str(SCRIPT), "--repo", str(ROOT), "--db", str(self.path),
                               "--agent", "multitool-03"], cwd=self.temp.name, input=payload,
                              capture_output=True, timeout=15)
        self.assertEqual(proc.returncode, 0, proc.stderr)
        self.assertEqual(proc.stderr, b"")
        replies = [json.loads(line) for line in proc.stdout.splitlines()]
        self.assertEqual([x["id"] for x in replies], [None, 1, 2, 3, 4])
        self.assertEqual(replies[0]["error"]["code"], -32700)
        self.assertEqual(self.bus.status()[0]["title"], "Тест")
        self.assertEqual(self.bus.agents()[0]["id"], "multitool-03")

    @unittest.skipUnless(shutil.which("git"), "Git not installed")
    def test_repo_default_db_shared_even_from_outside_checkout(self):
        repo = Path(self.temp.name) / "Папка проекта"
        repo.mkdir()
        subprocess.run(["git", "init", str(repo)], check=True, capture_output=True)
        env = os.environ.copy()
        env.pop("G134_AI_BUS_DB", None)
        req = {"jsonrpc": "2.0", "id": 1, "method": "tools/call", "params": {
            "_meta": {VERSION_KEY: MODERN}, "name": "bus_join", "arguments": {"role": "MCP"}}}
        proc = subprocess.run([sys.executable, str(SCRIPT), "--repo", str(repo)], cwd=self.temp.name,
                              env=env, input=(json.dumps(req) + "\n").encode(), capture_output=True, timeout=15)
        self.assertEqual(proc.returncode, 0, proc.stderr)
        self.assertFalse(json.loads(proc.stdout)["result"]["isError"])
        shared = Bus(repo / ".git" / "g134-ai-bus" / "bus.sqlite3")
        try:
            self.assertEqual(shared.agents()[0]["id"], "multitool-01")
        finally:
            shared.close()


if __name__ == "__main__":
    unittest.main()
