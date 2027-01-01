"""Transactional, advisory coordination for local AI coding sessions (Python 3.10+)."""
from __future__ import annotations

import argparse
from contextlib import contextmanager
import json
import os
from pathlib import Path, PurePosixPath
import re
import sqlite3
import subprocess
import sys
import time

SCHEMA = """
CREATE TABLE IF NOT EXISTS agents (
    id TEXT PRIMARY KEY, role TEXT NOT NULL, joined INTEGER NOT NULL, seen INTEGER NOT NULL
);
CREATE TABLE IF NOT EXISTS tasks (
    id INTEGER PRIMARY KEY,
    title TEXT NOT NULL, description TEXT NOT NULL,
    scopes TEXT NOT NULL, dependencies TEXT NOT NULL,
    priority INTEGER NOT NULL,
    state TEXT NOT NULL CHECK(state IN ('queued','active','blocked','done')),
    preferred TEXT, owner TEXT, lease_until INTEGER,
    summary TEXT NOT NULL DEFAULT '', checks TEXT NOT NULL DEFAULT '',
    commit_ref TEXT NOT NULL DEFAULT '',
    created INTEGER NOT NULL, updated INTEGER NOT NULL
);
CREATE TABLE IF NOT EXISTS events (
    id INTEGER PRIMARY KEY,
    at INTEGER NOT NULL, actor TEXT NOT NULL, kind TEXT NOT NULL,
    task_id INTEGER REFERENCES tasks(id), target TEXT,
    detail TEXT NOT NULL
);
CREATE INDEX IF NOT EXISTS task_state ON tasks(state, priority, id);
CREATE INDEX IF NOT EXISTS event_target ON events(target, id);
"""
LEASE_SECONDS = 30 * 60


class BusError(Exception):
    pass


def identity(value: str) -> str:
    value = value.strip().lower()
    if not re.fullmatch(r"[a-z0-9][a-z0-9_.-]{0,63}", value):
        raise BusError("Agent ID: use 1–64 letters a-z, digits, dot, underscore or hyphen")
    return value


def scope(value: str) -> str:
    # Treat case-only paths as conflicting on every platform (Windows worktrees).
    value = value.strip().replace("\\", "/")
    if value == ".":
        return value
    p = PurePosixPath(value)
    if not value or p.is_absolute() or ":" in value or ".." in p.parts or not p.parts:
        raise BusError(f"Scope must be a repository-relative path: {value!r}")
    if any(c in value for c in "*?[]\0"):
        raise BusError("Use literal file/directory paths, not glob patterns")
    return p.as_posix().casefold()


def overlaps(a: str, b: str) -> bool:
    return a == "." or b == "." or a == b or a.startswith(b + "/") or b.startswith(a + "/")


def default_db() -> Path:
    override = os.environ.get("G134_AI_BUS_DB")
    if override:
        return Path(override).expanduser().resolve()
    # Worktrees of the same repository use a common database, not tracked by Git.
    try:
        root = subprocess.check_output(
            ["git", "rev-parse", "--path-format=absolute", "--git-common-dir"],
            text=True, encoding="utf-8", stderr=subprocess.DEVNULL,
        ).strip()
    except (OSError, subprocess.CalledProcessError) as exc:
        raise BusError("Run from the G134Office Git checkout or set G134_AI_BUS_DB") from exc
    return Path(root) / "g134-ai-bus" / "bus.sqlite3"


class Bus:
    def __init__(self, path: Path, now=None):
        path.parent.mkdir(parents=True, exist_ok=True)
        self.db = sqlite3.connect(path, timeout=10, isolation_level=None)
        self.db.row_factory = sqlite3.Row
        self.db.execute("PRAGMA foreign_keys=ON")
        self.db.execute("PRAGMA busy_timeout=10000")
        self.db.execute("PRAGMA journal_mode=WAL")
        self.db.executescript(SCHEMA)
        self.now = now or (lambda: int(time.time()))

    def close(self):
        self.db.close()

    @contextmanager
    def write(self):
        self.db.execute("BEGIN IMMEDIATE")
        try:
            yield
        except BaseException:
            self.db.rollback()
            raise
        else:
            self.db.commit()

    def event(self, actor, kind, task_id=None, target=None, detail=None):
        now = self.now()
        self.db.execute(
            "INSERT INTO agents(id,role,joined,seen) VALUES(?, '', ?, ?) ON CONFLICT(id) DO UPDATE SET seen=excluded.seen",
            (actor, now, now),
        )
        self.db.execute(
            "INSERT INTO events(at,actor,kind,task_id,target,detail) VALUES(?,?,?,?,?,?)",
            (self.now(), actor, kind, task_id, target, json.dumps(detail or {}, ensure_ascii=False)),
        )

    def join(self, actor, role):
        with self.write():
            now = self.now()
            self.db.execute(
                """INSERT INTO agents(id,role,joined,seen) VALUES(?,?,?,?)
                   ON CONFLICT(id) DO UPDATE SET role=excluded.role,seen=excluded.seen""",
                (actor, role, now, now),
            )
            self.event(actor, "joined", detail={"role": role})
            return next(a for a in self.agents() if a["id"] == actor)

    def agents(self):
        rows = self.db.execute(
            """SELECT a.*, t.id AS task_id, t.lease_until
               FROM agents a LEFT JOIN tasks t ON t.owner=a.id AND t.state='active'
               ORDER BY a.id"""
        )
        return [dict(row) | {"state": "no_active_task" if row["task_id"] is None else
                             ("stale" if row["lease_until"] <= self.now() else "active")} for row in rows]

    def row(self, task_id):
        row = self.db.execute("SELECT * FROM tasks WHERE id=?", (task_id,)).fetchone()
        if row is None:
            raise BusError(f"Unknown task #{task_id}")
        return row

    def task(self, row):
        result = dict(row)
        result["scopes"] = json.loads(row["scopes"])
        result["dependencies"] = json.loads(row["dependencies"])
        result["stale"] = row["state"] == "active" and row["lease_until"] <= self.now()
        return result

    def create(self, actor, title, description, scopes, dependencies=(), priority=0, preferred=None):
        if not title.strip():
            raise BusError("Task title is required")
        scopes = sorted({scope(s) for s in scopes})
        if not scopes:
            raise BusError("Declare at least one path scope (use '.' for exclusive whole-repository work)")
        deps = sorted(set(dependencies))
        with self.write():
            for dep in deps:
                self.row(dep)
            now = self.now()
            cur = self.db.execute(
                """INSERT INTO tasks(title,description,scopes,dependencies,priority,state,preferred,created,updated)
                   VALUES(?,?,?,?,?,'queued',?,?,?)""",
                (title.strip(), description, json.dumps(scopes), json.dumps(deps), priority, preferred, now, now),
            )
            task_id = cur.lastrowid
            self.event(actor, "created", task_id, preferred, {"title": title})
            return self.task(self.row(task_id))

    def conflict(self, row, active):
        for other in active:
            for a in json.loads(row["scopes"]):
                for b in json.loads(other["scopes"]):
                    if overlaps(a, b):
                        return f"Scope {a!r} conflicts with #{other['id']} ({other['owner']}, {b!r})"
        return None

    def unavailable(self, row, actor, active):
        if row["state"] != "queued":
            return f"Task is {row['state']}"
        if row["preferred"] and row["preferred"] != actor:
            return f"Task is reserved for {row['preferred']}"
        missing = [d for d in json.loads(row["dependencies"]) if self.row(d)["state"] != "done"]
        if missing:
            return f"Waiting for tasks {missing}"
        return self.conflict(row, active)

    def claim(self, actor, task_id=None, lease=LEASE_SECONDS):
        if not 60 <= lease <= 24 * 3600:
            raise BusError("Lease must be between 60 and 86400 seconds")
        with self.write():
            active = list(self.db.execute("SELECT * FROM tasks WHERE state='active'"))
            if any(row["owner"] == actor for row in active):
                raise BusError("Agent already has an active task; finish, block or hand it off first")
            if task_id is not None:
                row = self.row(task_id)
                problem = self.unavailable(row, actor, active)
                if problem:
                    raise BusError(problem)
            else:
                row = next((r for r in self.db.execute(
                    "SELECT * FROM tasks WHERE state='queued' ORDER BY priority DESC, id"
                ) if not self.unavailable(r, actor, active)), None)
                if row is None:
                    raise BusError("No available task (dependencies, reservations or scope locks may be pending)")
            now = self.now()
            self.db.execute(
                "UPDATE tasks SET state='active',owner=?,lease_until=?,updated=? WHERE id=?",
                (actor, now + lease, now, row["id"]),
            )
            self.event(actor, "claimed", row["id"], detail={"lease_until": now + lease})
            return self.task(self.row(row["id"]))

    def owned(self, task_id, actor):
        row = self.row(task_id)
        if row["state"] != "active" or row["owner"] != actor:
            raise BusError("Task is not actively owned by this agent")
        if row["lease_until"] <= self.now():
            raise BusError("Lease expired. Stop editing and coordinate recovery with the maintainer.")
        return row

    def heartbeat(self, actor, task_id, lease=LEASE_SECONDS):
        if not 60 <= lease <= 24 * 3600:
            raise BusError("Lease must be between 60 and 86400 seconds")
        with self.write():
            self.owned(task_id, actor)
            now = self.now()
            self.db.execute("UPDATE tasks SET lease_until=?,updated=? WHERE id=?", (now + lease, now, task_id))
            self.event(actor, "heartbeat", task_id, detail={"lease_until": now + lease})
            return self.task(self.row(task_id))

    def extend(self, actor, task_id, scopes):
        new_scopes = {scope(s) for s in scopes}
        with self.write():
            row = self.owned(task_id, actor)
            merged = sorted(set(json.loads(row["scopes"])) | new_scopes)
            candidate = dict(row) | {"scopes": json.dumps(merged)}
            active = list(self.db.execute("SELECT * FROM tasks WHERE state='active' AND id<>?", (task_id,)))
            problem = self.conflict(candidate, active)
            if problem:
                raise BusError(problem)
            self.db.execute("UPDATE tasks SET scopes=?,updated=? WHERE id=?", (json.dumps(merged), self.now(), task_id))
            self.event(actor, "scope_extended", task_id, detail={"scopes": merged})
            return self.task(self.row(task_id))

    def transition(self, actor, task_id, kind, summary, checks="", commit_ref="", target=None):
        if kind not in ("done", "blocked", "handoff"):
            raise BusError("Invalid task transition")
        if not summary.strip():
            raise BusError("A summary or reason is required")
        if kind == "done" and not checks.strip():
            raise BusError("Describe checks actually run, or explain why none could run")
        if kind == "handoff" and (not target or target == actor):
            raise BusError("Specify another agent as recipient")
        with self.write():
            row = self.owned(task_id, actor)
            state = "queued" if kind == "handoff" else kind
            preferred = target if kind == "handoff" else row["preferred"]
            self.db.execute(
                """UPDATE tasks SET state=?,preferred=?,owner=NULL,lease_until=NULL,
                   summary=?,checks=?,commit_ref=?,updated=? WHERE id=?""",
                (state, preferred, summary, checks, commit_ref, self.now(), task_id),
            )
            self.event(actor, kind, task_id, target, {"summary": summary, "checks": checks, "commit": commit_ref})
            return self.task(self.row(task_id))

    def requeue(self, actor, task_id, reason, preferred=None, recover_stale=False):
        if not reason.strip():
            raise BusError("Recovery reason is required")
        with self.write():
            row = self.row(task_id)
            stale = row["state"] == "active" and row["lease_until"] <= self.now()
            if row["state"] == "active" and not (stale and recover_stale):
                raise BusError("Active tasks require an expired lease and explicit --recover-stale confirmation")
            if row["state"] not in ("active", "blocked", "queued"):
                raise BusError("Completed tasks are immutable; create a follow-up task")
            self.db.execute(
                "UPDATE tasks SET state='queued',preferred=?,owner=NULL,lease_until=NULL,summary=?,updated=? WHERE id=?",
                (preferred, reason, self.now(), task_id),
            )
            self.event(actor, "requeued", task_id, preferred, {"reason": reason, "recovered_stale": stale})
            return self.task(self.row(task_id))

    def message(self, actor, target, text, task_id=None):
        if not text.strip():
            raise BusError("Message is empty")
        with self.write():
            if task_id is not None:
                self.row(task_id)
            self.event(actor, "message", task_id, target, {"text": text})
            return {"sent": True, "target": target or "all"}

    def status(self):
        return [self.task(row) for row in self.db.execute(
            "SELECT * FROM tasks ORDER BY CASE state WHEN 'active' THEN 0 WHEN 'blocked' THEN 1 WHEN 'queued' THEN 2 ELSE 3 END, priority DESC, id"
        )]

    def events(self, after=0, actor=None, limit=100):
        if after < 0 or not 1 <= limit <= 1000:
            raise BusError("Invalid event cursor or limit")
        rows = self.db.execute(
            """SELECT * FROM events WHERE id>? AND (? IS NULL OR target IS NULL OR target=? OR actor=?)
               ORDER BY id LIMIT ?""",
            (after, actor, actor, actor, limit),
        )
        return [dict(row) | {"detail": json.loads(row["detail"])} for row in rows]


def cli(argv=None):
    for stream in (sys.stdout, sys.stderr):
        if hasattr(stream, "reconfigure"):
            stream.reconfigure(encoding="utf-8")
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--db", type=Path, help="Local SQLite path; default is shared Git metadata directory")
    parser.add_argument("--agent", default=os.environ.get("G134_AI_AGENT"), help="Unique session ID")
    sub = parser.add_subparsers(dest="command", required=True)
    join = sub.add_parser("join")
    join.add_argument("--role", default="")
    sub.add_parser("agents")
    add = sub.add_parser("add")
    add.add_argument("title")
    add.add_argument("--description", default="")
    add.add_argument("--scope", action="append", required=True)
    add.add_argument("--depends", action="append", type=int, default=[])
    add.add_argument("--priority", type=int, default=0)
    add.add_argument("--to")
    claim = sub.add_parser("claim")
    claim.add_argument("task", type=int, nargs="?")
    claim.add_argument("--lease", type=int, default=LEASE_SECONDS)
    heartbeat = sub.add_parser("heartbeat")
    heartbeat.add_argument("task", type=int)
    heartbeat.add_argument("--lease", type=int, default=LEASE_SECONDS)
    extend = sub.add_parser("extend")
    extend.add_argument("task", type=int)
    extend.add_argument("--scope", action="append", required=True)
    for cmd in ("done", "block", "handoff"):
        p = sub.add_parser(cmd)
        p.add_argument("task", type=int)
        p.add_argument("--summary", required=True)
        p.add_argument("--checks", required=cmd == "done", default="")
        p.add_argument("--commit", default="")
        if cmd == "handoff":
            p.add_argument("--to", required=True)
    recover = sub.add_parser("requeue")
    recover.add_argument("task", type=int)
    recover.add_argument("--reason", required=True)
    recover.add_argument("--to")
    recover.add_argument("--recover-stale", action="store_true")
    msg = sub.add_parser("message")
    msg.add_argument("text")
    msg.add_argument("--to")
    msg.add_argument("--task", type=int)
    sub.add_parser("status")
    show = sub.add_parser("show")
    show.add_argument("task", type=int)
    events = sub.add_parser("events")
    events.add_argument("--after", type=int, default=0)
    events.add_argument("--limit", type=int, default=100)
    args = parser.parse_args(argv)
    bus = None
    try:
        actor = identity(args.agent) if args.agent else None
        if args.command not in ("status", "show", "events", "agents") and not actor:
            raise BusError("Specify --agent or G134_AI_AGENT (unique per coding session)")
        target = identity(args.to) if getattr(args, "to", None) else None
        bus = Bus(args.db or default_db())
        cmd = args.command
        if cmd == "join":
            result = bus.join(actor, args.role)
        elif cmd == "agents":
            result = bus.agents()
        elif cmd == "add":
            result = bus.create(actor, args.title, args.description, args.scope, args.depends, args.priority, target)
        elif cmd == "claim":
            result = bus.claim(actor, args.task, args.lease)
        elif cmd == "heartbeat":
            result = bus.heartbeat(actor, args.task, args.lease)
        elif cmd == "extend":
            result = bus.extend(actor, args.task, args.scope)
        elif cmd in ("done", "block", "handoff"):
            result = bus.transition(actor, args.task, "blocked" if cmd == "block" else cmd,
                                    args.summary, args.checks, args.commit, target)
        elif cmd == "requeue":
            result = bus.requeue(actor, args.task, args.reason, target, args.recover_stale)
        elif cmd == "message":
            result = bus.message(actor, target, args.text, args.task)
        elif cmd == "status":
            result = bus.status()
        elif cmd == "show":
            result = bus.task(bus.row(args.task))
        else:
            result = bus.events(args.after, actor, args.limit)
        print(json.dumps(result, ensure_ascii=False, indent=2))
        return 0
    except (BusError, sqlite3.Error, OSError) as exc:
        print(f"AI Bus: {exc}", file=sys.stderr)
        return 2
    finally:
        if bus is not None:
            bus.close()


if __name__ == "__main__":
    sys.exit(cli())
