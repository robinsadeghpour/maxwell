#!/usr/bin/env python3
"""Auto-continue end to end, in an invented world: Maxwell Dev with a stand-in `claude`, four accounts in a
temporary folder, and one background session the script drives through every rung of LimitFailover:

  1. its turn stops at the 5-hour limit on w1      -> it continues on w2 (the roomiest), never on `me` (skipped)
  2. it hits the weekly limit on w2, API rung off  -> it waits for its reset
  3. the API rung is turned on in the config       -> it continues on `api`
  4. the API account's spend passes the cap        -> Maxwell stops it there
  5. w1's limit lifts                              -> it continues on w1

Nothing here touches a real account or session. Run after ./build.sh:  python3 scripts/check-auto-continue.py
"""
import datetime as dt
import json
import os
import shutil
import subprocess
import sys
import tempfile
import time

REPO = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
APP = os.path.join(REPO, "build", "Maxwell.app", "Contents", "MacOS", "Maxwell")
SID = "5e55a1d0-0000-4000-8000-0000000a0c0e"
SHORT = SID[:8]

FAKE_CLAUDE = r'''#!/usr/bin/env python3
import json, os, sys, time
WORLD = os.path.dirname(os.path.abspath(__file__))
acct = os.environ.get("CLAUDE_CONFIG_DIR", "")
args = sys.argv[1:]
agents = os.path.join(acct, "agents.json")
with open(os.path.join(WORLD, "calls.log"), "a") as f: f.write(os.path.basename(acct) + " " + json.dumps(args) + "\n")
def load(): return json.load(open(agents)) if os.path.exists(agents) else []
def save(l):
    json.dump(l, open(agents, "w"))
    os.makedirs(os.path.join(acct, "sessions"), exist_ok=True)
    open(os.path.join(acct, "sessions", ".touch"), "w").write(str(time.time()))
def hook(sid, name, **extra):
    line = {"ts": int(time.time() * 1000), "configDir": acct, "hook": dict(session_id=sid, hook_event_name=name, cwd=os.getcwd(), **extra)}
    with open(os.path.join(WORLD, "state", "events.jsonl"), "a") as f: f.write(json.dumps(line) + "\n")
if args[:2] == ["agents", "--json"]:
    print(json.dumps(load()))
elif args[:2] == ["--bg", "--resume"]:
    sid = args[2]
    prompt = args[-1] if len(args) > 3 and not args[-1].startswith("-") and args[-2] not in ("--name", "--model") else None
    l = [e for e in load() if e["sessionId"] != sid]
    l.append({"sessionId": sid, "id": sid[:8], "cwd": os.getcwd(), "kind": "background", "pid": 4242, "status": "busy" if prompt else "idle",
              "name": "mxtest-auto", "startedAt": int(time.time() * 1000)})
    save(l)
    if prompt: hook(sid, "UserPromptSubmit", prompt=prompt)
    print("backgrounded · " + sid[:8] + " · mxtest-auto")
elif args[:1] == ["stop"]:
    l = load()
    for e in l:
        if e["id"] == args[1]: e.pop("pid", None); e.pop("status", None); e["state"] = "stopped"
    save(l)
    print("stopped " + args[1])
elif "-p" in args:
    print(json.dumps({"result": "unsure", "total_cost_usd": 0}))
else:
    sys.exit("stand-in claude: not part of the check: " + " ".join(args))
'''


def main():
    if not os.path.exists(APP):
        sys.exit("build Maxwell Dev first: ./build.sh")
    world = os.path.realpath(tempfile.mkdtemp(prefix="mx-auto-continue-"))  # the stand-in sees /private/var
    state, proj = os.path.join(world, "state"), os.path.join(world, "proj")
    os.makedirs(state)
    os.makedirs(proj)
    accounts = {a: os.path.join(world, a) for a in ("w1", "w2", "w3", "me", "api")}
    for d in accounts.values():
        os.makedirs(os.path.join(d, "sessions"))
        json.dump({"projects": {proj: {"hasTrustDialogAccepted": True}}}, open(os.path.join(d, ".claude.json"), "w"))
    claude = os.path.join(world, "claude")
    open(claude, "w").write(FAKE_CLAUDE)
    os.chmod(claude, 0o755)
    config = os.path.join(world, "config")
    base = "".join(f"account = {a} {d}\n" for a, d in accounts.items()) + (
        "auto-continue = on\nauto-continue-skip = me\napi-account = api\njudge = off\nauto-titles = off\n"
        "notify = false\nphone-relay = off\ncrash-reports = off\nskip-permissions = off\n")
    open(config, "w").write(base)
    events = os.path.join(state, "events.jsonl")
    slug = "".join(c if c.isascii() and c.isalnum() else "-" for c in proj)
    transcript = os.path.join(accounts["w1"], "projects", slug, SID + ".jsonl")
    os.makedirs(os.path.dirname(transcript))
    open(transcript, "w").write(json.dumps({"type": "assistant", "message": {"model": "claude-haiku-5-5", "content": [{"type": "text", "text": "working"}]}}) + "\n")

    def write(line):
        with open(events, "a") as f:
            f.write(json.dumps(line) + "\n")

    def hook(acct, name, **extra):
        write({"ts": int(time.time() * 1000), "configDir": accounts[acct],
               "hook": dict(session_id=SID, hook_event_name=name, cwd=proj, transcript_path=transcript, **extra)})

    def usage(acct, pct, sid=None, cost=None, reset_in=3 * 3600):
        u = {"session_id": sid, "rate_limits": None if pct is None else {"five_hour": {"used_percentage": pct, "resets_at": int(time.time()) + reset_in}},
             "context_window": None, "cost": None if cost is None else {"total_cost_usd": cost}}
        write({"ts": int(time.time() * 1000), "configDir": accounts[acct], "usage": u})

    def limit_line(kind, minutes):
        at = dt.datetime.now().astimezone() + dt.timedelta(minutes=minutes)
        clock = at.strftime("%I:%M%p").lstrip("0").lower()
        return f"You've hit your {kind} limit · resets {clock}"

    for a, pct in (("w1", 10), ("w2", 40), ("w3", 100), ("me", 0)):
        usage(a, pct)
    json.dump([{"sessionId": SID, "id": SHORT, "cwd": proj, "kind": "background", "pid": 4242, "status": "busy", "name": "mxtest-auto",
                "startedAt": int(time.time() * 1000)}], open(os.path.join(accounts["w1"], "agents.json"), "w"))
    hook("w1", "SessionStart", source="startup")
    hook("w1", "UserPromptSubmit", prompt="mxtest-auto: build the thing")

    env = dict(os.environ, MAXWELL_CONFIG=config, MAXWELL_STATE_DIR=state, MAXWELL_CLAUDE=claude)
    log = open(os.path.join(world, "maxwell.log"), "w")
    app = subprocess.Popen([APP, "--quit-after", "600"], env=env, stdout=log, stderr=log)
    calls, moves = os.path.join(world, "calls.log"), os.path.join(state, "continue.log")
    failures = []

    def read(path):
        return open(path).read() if os.path.exists(path) else ""

    def wait(what, ok, seconds=40):
        end = time.time() + seconds
        while time.time() < end:
            if ok():
                print(f"ok    {what}")
                return True
            time.sleep(0.5)
        failures.append(what)
        print(f"FAIL  {what}\n      continue.log:\n" + read(moves) + "      calls:\n" + read(calls)[-1500:])
        return False

    try:
        time.sleep(8)
        # The limit lifts in two minutes: step 5 waits for it.
        lift = 2
        hook("w1", "StopFailure", error="rate_limit", last_assistant_message=limit_line("5-hour", lift))
        lifted_at = time.time() + lift * 60
        wait("limit on w1: continues on w2 with \"continue\", not on me",
             lambda: "w1 → w2  moved" in read(moves) and '"--resume", "' + SID in read(calls) and "w2 [" in read(calls)
             and "me [\"--bg\"" not in read(calls))
        usage("w2", 40, sid=SID)
        hook("w2", "StopFailure", error="rate_limit", last_assistant_message=limit_line("weekly", 600))
        wait("limit on w2 too, API rung off: waits for its reset", lambda: "waits on w2" in read(moves))

        open(config, "w").write(base + "api-daily-cap = 1\n")
        wait("API rung on: continues on API billing", lambda: "w2 → api  moved" in read(moves) and "api [\"--bg\"" in read(calls))
        usage("api", None, sid=SID, cost=0.4)
        usage("api", None, sid=SID, cost=1.3)
        wait("spend passes the $1 cap: Maxwell stops it on the API account",
             lambda: "api [\"stop\", \"" + SHORT in read(calls) and "stopped on api  API cap $1.00 reached" in read(moves))
        lines_before = read(moves).count("→ api")
        wait("still capped: it does not go back to the API", lambda: read(moves).count("→ api") == lines_before, seconds=5)
        wait("w1's limit lifts: it continues on w1", lambda: "api → w1  moved" in read(moves), seconds=max(40, lifted_at - time.time() + 60))
        # Claude Code 2.1.352 asks before a conversation continues under another login. w3, full until
        # now, has room but is signed in as someone else: a limit on w1 waits rather than leave the session
        # on that question.
        for a, login in (("w1", "login-1"), ("w3", "login-3")):
            cfg = os.path.join(accounts[a], ".claude.json")
            j = json.load(open(cfg)); j["oauthAccount"] = {"accountUuid": login}; json.dump(j, open(cfg, "w"))
        with open(os.path.join(accounts["w1"], "projects", slug, SID + ".jsonl"), "a") as f:
            f.write(json.dumps({"type": "session-owner", "accountUuid": "login-1", "via": "login", "sessionId": SID}) + "\n")
        usage("w3", 5)
        time.sleep(65)  # past the minute Maxwell keeps what it read about owners
        hook("w1", "StopFailure", error="rate_limit", last_assistant_message=limit_line("5-hour", 300))
        wait("w3 has room but is another login: it waits on w1 instead of moving",
             lambda: "waits on w1" in read(moves) and "would first ask you to share its history" in read(moves) and "w1 → w3" not in read(moves))
        moved = [l for l in read(calls).splitlines() if '"--resume"' in l and '"continue"' in l]
        if [l.split(" ")[0] for l in moved] != ["w2", "api", "w1"]:
            failures.append(f"one \"continue\" per move, on w2, api, then w1 (saw {[l.split(' ')[0] for l in moved]})")
        if read(moves).count("stopped on api") != 1:
            failures.append("stopped once at the cap")
    finally:
        app.terminate()
        app.wait(timeout=20)
    print("\n" + read(moves))
    if failures:
        print(f"{len(failures)} failed; world kept at {world}")
        sys.exit(1)
    shutil.rmtree(world)
    print("auto-continue check: all passed")


if __name__ == "__main__":
    main()
