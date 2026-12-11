#!/usr/bin/env python3
"""Agents counter for the dashboard's `agents_counter` config key: prints one JSON object
{"total", "objectif", "sessions_au_travail", "sous_agents"} on stdout.

  agents_counter.py [--objectif N] [--test]

sessions_au_travail: herdr agents whose status is "working" (`herdr agent list`).
sous_agents: omp sub-agents still running under any agent herdr lists. omp writes each sub-agent's
transcript in a folder named after its parent's session file (`<session>/<Name>.jsonl`, nested
sub-agents one folder deeper). A sub-agent is finished once its transcript logs `session_exit`, a
successful `yield`, or a model answer that calls no tool.
A failure (herdr not answering) exits non-zero: the pane then shows `?`.
"""
import argparse
import json
import os
import subprocess
import tempfile
import time
from pathlib import Path

# An unfinished transcript untouched for an hour belongs to a sub-agent killed with its parent.
STALE_SECONDS = 3600


def running(lines):
    """True when a sub-agent transcript (its JSONL lines) has not finished."""
    last = None
    for line in lines:
        try:
            entry = json.loads(line)
        except ValueError:
            continue  # the line omp is writing right now
        if entry.get("customType") == "session_exit":
            return False
        if entry.get("type") == "message":
            last = entry["message"]
    if last is None:
        return True  # just spawned
    if last.get("role") == "assistant":
        return last.get("stopReason") == "toolUse"
    return not (last.get("role") == "toolResult" and last.get("toolName") == "yield" and not last.get("isError"))


def count(herdr_agent_list, now):
    """(sessions at work, running sub-agents) from the stdout of `herdr agent list`."""
    agents = json.loads(herdr_agent_list)["result"]["agents"]
    sessions = sum(a.get("agent_status") == "working" for a in agents)
    sub_agents = 0
    for agent in agents:
        session = agent.get("agent_session") or {}
        # shortcut: only omp transcripts are read; add Claude Code's <session>/subagents/ once a builder runs it in herdr
        if session.get("agent") != "omp" or session.get("kind") != "path":
            continue
        for f in Path(session["value"]).with_suffix("").rglob("*.jsonl"):
            if f.name.startswith("__"):  # __advisor.jsonl is no sub-agent
                continue
            try:
                if now - f.stat().st_mtime > STALE_SECONDS:
                    continue
                with f.open(errors="replace") as lines:  # the line being written may end mid-character
                    sub_agents += running(lines)
            except FileNotFoundError:
                continue  # session folder removed while counting
    return sessions, sub_agents


def test():
    def msg(**message):
        return json.dumps({"type": "message", "message": message})

    exit_line = json.dumps({"type": "custom", "customType": "session_exit"})
    tool_call = msg(role="assistant", stopReason="toolUse")
    transcripts = {
        "Spawned.jsonl": [json.dumps({"type": "session"})],
        "InTool.jsonl": [tool_call],
        "AwaitingModel.jsonl": [tool_call, msg(role="toolResult", toolName="bash")],
        "YieldRefused.jsonl": [tool_call, msg(role="toolResult", toolName="yield", isError=True)],
        "Parent/Parent.Nested.jsonl": [tool_call, '{"type": "mess'],
        "Yielded.jsonl": [tool_call, msg(role="toolResult", toolName="yield", isError=False)],
        "Answered.jsonl": [msg(role="assistant", stopReason="stop")],
        "Failed.jsonl": [msg(role="assistant", stopReason="error")],
        "Exited.jsonl": [tool_call, exit_line],
        "__advisor.jsonl": [tool_call],
        "Stale.jsonl": [tool_call],
    }
    with tempfile.TemporaryDirectory() as tmp:
        session_dir = Path(tmp, "2026-11-17T14-12-32-346Z_01a1")
        for name, lines in transcripts.items():
            (session_dir / name).parent.mkdir(parents=True, exist_ok=True)
            (session_dir / name).write_text("\n".join(lines) + "\n")
        now = time.time()
        stale = now - STALE_SECONDS - 1
        os.utime(session_dir / "Stale.jsonl", (stale, stale))
        herdr_output = json.dumps({"id": "cli:agent:list", "result": {"agents": [
            {"agent": "omp", "agent_status": "working",
             "agent_session": {"agent": "omp", "kind": "path", "value": f"{session_dir}.jsonl"}},
            {"agent": "omp", "agent_status": "done",
             "agent_session": {"agent": "omp", "kind": "path", "value": f"{tmp}/no-sub-agent.jsonl"}},
            {"agent": "claude", "agent_status": "working", "agent_session": {"agent": "claude", "kind": "id", "value": "x"}},
            {"agent": "codex", "agent_status": "idle"},
        ]}})
        got = count(herdr_output, now)
    assert got == (2, 5), got
    print("ok")


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--objectif", type=int, default=0, help="target number of agents at work, passed through to the pane")
    parser.add_argument("--test", action="store_true", help="run the self-test on fixed data, then exit")
    args = parser.parse_args()
    if args.test:
        return test()
    listed = subprocess.run(["herdr", "agent", "list"], capture_output=True, text=True, timeout=20, check=True)
    sessions, sub_agents = count(listed.stdout, time.time())
    print(json.dumps({"total": sessions + sub_agents, "objectif": args.objectif,
                      "sessions_au_travail": sessions, "sous_agents": sub_agents}))


if __name__ == "__main__":
    main()
