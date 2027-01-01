from pathlib import Path
import subprocess
import shutil
from unittest.mock import patch
import sys
import tempfile
import threading
import unittest

from tools.ai_bus.bus import Bus, BusError, default_db, overlaps, scope


class BusTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.path = Path(self.tmp.name) / "bus.sqlite3"
        self.clock = 1000
        self.bus = Bus(self.path, lambda: self.clock)

    def tearDown(self):
        self.bus.close()
        self.tmp.cleanup()

    def add(self, path, **kwargs):
        return self.bus.create("maintainer", "task", "", [path], **kwargs)["id"]

    def test_scope_and_windows_paths(self):
        self.assertEqual(scope(r"SRC\Main.kt"), "src/main.kt")
        self.assertTrue(overlaps("src", "src/main.kt"))
        self.assertFalse(overlaps("src/a", "src/ab"))
        self.assertTrue(overlaps(".", "cpp"))
        for bad in ("../outside", "/absolute", "D:/root", "src/*", ""):
            with self.assertRaises(BusError):
                scope(bad)

    def test_exclusive_claim_and_independent_tasks(self):
        a = self.add("src/main")
        b = self.add("src/main/App.kt")
        c = self.add("cpp/web")
        self.bus.claim("codex", a)
        with self.assertRaisesRegex(BusError, "conflicts"):
            self.bus.claim("grok", b)
        self.assertEqual(self.bus.claim("grok")["id"], c)
        with self.assertRaisesRegex(BusError, "already"):
            self.bus.claim("grok", b)
        self.bus.transition("codex", a, "done", "Fixed", "Tests passed")
        self.assertEqual(self.bus.claim("claude", b)["owner"], "claude")

    def test_dependencies_and_priority(self):
        a = self.add("src", priority=1)
        b = self.add("cpp", dependencies=[a], priority=100)
        c = self.add("docs", priority=2)
        self.assertEqual(self.bus.claim("codex")["id"], c)
        with self.assertRaisesRegex(BusError, "Waiting"):
            self.bus.claim("grok", b)
        self.bus.claim("grok", a)
        self.bus.transition("grok", a, "done", "Finished", "No code changes")
        self.assertEqual(self.bus.claim("gemini")["id"], b)

    def test_handoff_and_messages(self):
        a = self.add("cpp/web")
        self.bus.claim("codex", a)
        self.bus.message("codex", "grok", "Details", a)
        self.bus.transition("codex", a, "handoff", "Continue export fix", "test X", "abc", "grok")
        with self.assertRaisesRegex(BusError, "reserved"):
            self.bus.claim("claude", a)
        self.assertEqual(self.bus.claim("grok", a)["summary"], "Continue export fix")
        with self.assertRaises(BusError):
            self.bus.transition("codex", a, "done", "wrong owner", "Tests")
        self.assertFalse(any(e["kind"] == "message" for e in self.bus.events(actor="claude")))
        self.assertTrue(any(e["kind"] == "message" for e in self.bus.events(actor="grok")))
        self.assertEqual(self.bus.events(after=2)[0]["id"], 3)

    def test_stale_lock_requires_explicit_recovery(self):
        a = self.add("src")
        b = self.add("src/foo")
        self.bus.claim("codex", a, lease=60)
        self.clock += 30
        self.bus.heartbeat("codex", a, lease=60)
        self.clock += 61
        self.assertTrue(self.bus.task(self.bus.row(a))["stale"])
        with self.assertRaisesRegex(BusError, "conflicts"):
            self.bus.claim("grok", b)
        with self.assertRaisesRegex(BusError, "expired"):
            self.bus.heartbeat("codex", a)
        with self.assertRaisesRegex(BusError, "explicit"):
            self.bus.requeue("maintainer", a, "expired")
        self.bus.requeue("maintainer", a, "old process verified stopped", recover_stale=True)
        self.assertEqual(self.bus.claim("grok", b)["id"], b)

    def test_block_and_done_validation(self):
        a = self.add("docs")
        self.bus.claim("codex", a)
        with self.assertRaisesRegex(BusError, "checks"):
            self.bus.transition("codex", a, "done", "Done")
        self.bus.transition("codex", a, "blocked", "Missing requirement")
        self.bus.requeue("maintainer", a, "Requirement supplied", preferred="gemini")
        self.bus.claim("gemini", a)
        self.bus.transition("gemini", a, "done", "Done", "Verified")
        with self.assertRaisesRegex(BusError, "immutable"):
            self.bus.requeue("maintainer", a, "try again")

    def test_agent_status_and_scope_extension(self):
        self.bus.join("codex", "Desktop")
        a = self.add("src")
        b = self.add("cpp")
        self.bus.claim("codex", a)
        self.bus.claim("grok", b)
        self.assertEqual(self.bus.agents()[0]["role"], "Desktop")
        self.assertEqual(self.bus.agents()[0]["state"], "active")
        with self.assertRaisesRegex(BusError, "conflicts"):
            self.bus.extend("codex", a, ["cpp/web"])
        self.assertEqual(self.bus.extend("codex", a, ["docs"])["scopes"], ["docs", "src"])
        self.assertEqual(self.bus.agents()[1]["task_id"], b)

    def test_concurrent_claims(self):
        a = self.add("src")
        b = self.add("src/A.kt")
        barrier = threading.Barrier(2)
        results = []
        def worker(actor, task):
            bus = Bus(self.path, lambda: self.clock)
            try:
                barrier.wait(timeout=5)
                bus.claim(actor, task)
                results.append("claimed")
            except BusError:
                results.append("rejected")
            finally:
                bus.close()
        threads = [threading.Thread(target=worker, args=("codex", a)),
                   threading.Thread(target=worker, args=("grok", b))]
        for t in threads:
            t.start()
        for t in threads:
            t.join(timeout=10)
        self.assertEqual(sorted(results), ["claimed", "rejected"])

    @unittest.skipUnless(shutil.which("git"), "Git not installed")
    def test_worktrees_share_database(self):
        repo = Path(self.tmp.name) / "repo"
        other = Path(self.tmp.name) / "other"
        repo.mkdir()
        def git(*args):
            subprocess.run(["git", "-C", str(repo), *args], check=True, capture_output=True)
        git("init")
        git("-c", "user.name=AI Bus Test", "-c", "user.email=test@example.invalid",
            "commit", "--allow-empty", "-m", "init")
        git("worktree", "add", "-b", "parallel", str(other))
        # default_db normally resolves relative to the CLI's actual working directory.
        import os
        previous = Path.cwd()
        try:
            with patch.dict(os.environ, {"G134_AI_BUS_DB": ""}):
                os.chdir(repo)
                first = default_db()
                os.chdir(other)
                second = default_db()
            self.assertEqual(first.resolve(), second.resolve())
            self.assertEqual(first.parent.name, "g134-ai-bus")
            initial = Bus(first)
            try:
                initial.create("maintainer", "Worktree task", "", ["cpp"])
            finally:
                initial.close()
            shared = Bus(second)
            try:
                self.assertEqual(shared.status()[0]["title"], "Worktree task")
            finally:
                shared.close()
        finally:
            os.chdir(previous)
            git("worktree", "remove", str(other))

    def test_cli_separate_processes(self):
        def run(*args, expected=0):
            p = subprocess.run([sys.executable, "-m", "tools.ai_bus", "--db", str(self.path), *args],
                               capture_output=True, text=True, encoding="utf-8")
            self.assertEqual(p.returncode, expected, p.stderr)
            return p.stdout
        run("--agent", "codex-01", "add", "Тест", "--scope", "cpp")
        run("--agent", "grok-01", "claim", "1")
        self.assertIn('"owner": "grok-01"', run("status"))
        run("--agent", "claude-01", "claim", "1", expected=2)


if __name__ == "__main__":
    unittest.main()
