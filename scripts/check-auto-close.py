#!/usr/bin/env python3
"""Auto-close end to end, in an invented world: Maxwell Dev with a stand-in `claude` and four finished sessions.

  done    says Safe to close, everything is clean -> closes by itself after the quiet time
  handed  handed its work to another session      -> closes too
  open    says Not done                           -> stays
  dirty   says Safe to close over uncommitted work -> stays

Nothing here touches a real account or session. Run after ./build.sh:  python3 scripts/check-auto-close.py
"""
import json
import os
import shutil
import subprocess
import sys
import tempfile
import time

REPO = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
APP = os.path.join(REPO, "build", "Maxwell.app", "Contents", "MacOS", "Maxwell")
QUIET = 18  # seconds; the setting takes minutes, 0.3m here
SESSIONS = {
    "done": ("aaaa0001-0000-4000-8000-000000000001", "Merged.\n\n**Safe to close** · login fix shipped"),
    "handed": ("bbbb0002-0000-4000-8000-000000000002", "Handed over.\n\n**Safe to close** · continues in mxtest-next"),
    "open": ("cccc0003-0000-4000-8000-000000000003", "Pushed.\n\n**Not done** · waiting on CI"),
    "dirty": ("dddd0004-0000-4000-8000-000000000004", "Merged.\n\n**Safe to close** · shipped"),
}

FAKE_CLAUDE = r'''#!/usr/bin/env python3
import json, os, sys
WORLD = os.path.dirname(os.path.abspath(__file__))
args = sys.argv[1:]
agents = os.path.join(WORLD, "agents.json")
with open(os.path.join(WORLD, "calls.log"), "a") as f: f.write(json.dumps(args) + "\n")
if args[:2] == ["agents", "--json"]:
    print(open(agents).read())
elif args[:1] == ["stop"]:
    left = [e for e in json.load(open(agents)) if e["id"] != args[1]]
    json.dump(left, open(agents, "w"))
    print("stopped " + args[1])
else:
    sys.exit("stand-in claude: not part of the check: " + " ".join(args))
'''


def git(folder, *args):
    subprocess.run(["git", "-C", folder, "-c", "user.name=ada", "-c", "user.email=ada@example.com", *args], check=True, capture_output=True)


def repo(world, name, dirty):
    """A repository on its main branch, pushed, with nothing left to merge."""
    folder, remote = os.path.join(world, name), os.path.join(world, name + ".git")
    subprocess.run(["git", "init", "-q", "--bare", "-b", "main", remote], check=True)
    subprocess.run(["git", "init", "-q", "-b", "main", folder], check=True)
    open(os.path.join(folder, "README.md"), "w").write("invented\n")
    git(folder, "add", ".")
    git(folder, "commit", "-qm", "first")
    git(folder, "remote", "add", "origin", remote)
    git(folder, "push", "-qu", "origin", "main")
    git(folder, "remote", "set-head", "origin", "main")
    if dirty:
        open(os.path.join(folder, "README.md"), "w").write("changed\n")
    return folder


def main():
    if not os.path.exists(APP):
        sys.exit("build Maxwell Dev first: ./build.sh")
    world = os.path.realpath(tempfile.mkdtemp(prefix="mx-auto-close-"))
    state, account = os.path.join(world, "state"), os.path.join(world, "w1")
    os.makedirs(state)
    os.makedirs(os.path.join(account, "sessions"))
    claude = os.path.join(world, "claude")
    open(claude, "w").write(FAKE_CLAUDE)
    os.chmod(claude, 0o755)
    config, log_path = os.path.join(world, "config"), os.path.join(world, "maxwell.log")
    open(config, "w").write(f"account = w1 {account}\nauto-close = {QUIET / 60}m\njudge = on\nauto-titles = off\n"
                            "notify = false\nphone-relay = off\ncrash-reports = off\n")
    folders = {n: repo(world, n, dirty=n == "dirty") for n in SESSIONS}
    listing, events = [], []
    for n, (sid, reply) in SESSIONS.items():
        slug = "".join(c if c.isascii() and c.isalnum() else "-" for c in folders[n])
        transcript = os.path.join(account, "projects", slug, sid + ".jsonl")
        os.makedirs(os.path.dirname(transcript))
        open(transcript, "w").write(json.dumps({"type": "assistant", "message": {"model": "claude-haiku-5-5", "content": [{"type": "text", "text": reply}]}}) + "\n")
        now = int(time.time() * 1000)
        listing.append({"sessionId": sid, "id": sid[:8], "cwd": folders[n], "kind": "background", "pid": 4242, "status": "idle", "name": "mxtest-" + n, "startedAt": now})
        for i, (event, extra) in enumerate([("SessionStart", {"source": "startup"}), ("UserPromptSubmit", {"prompt": "mxtest"}), ("Stop", {"last_assistant_message": reply})]):
            events.append({"ts": now + i, "configDir": account, "hook": dict(session_id=sid, hook_event_name=event, cwd=folders[n], transcript_path=transcript, **extra)})
    json.dump(listing, open(os.path.join(world, "agents.json"), "w"))
    open(os.path.join(state, "events.jsonl"), "w").write("".join(json.dumps(e) + "\n" for e in events))

    env = dict(os.environ, MAXWELL_CONFIG=config, MAXWELL_STATE_DIR=state, MAXWELL_CLAUDE=claude)
    started = time.time()
    log = open(log_path, "w")
    app = subprocess.Popen([APP, "--quit-after", "120"], env=env, stdout=log, stderr=log)

    def stopped():
        calls = open(os.path.join(world, "calls.log")).read().splitlines() if os.path.exists(os.path.join(world, "calls.log")) else []
        return [a[1] for a in map(json.loads, calls) if a[:1] == ["stop"]]

    failures, want = [], {SESSIONS[n][0][:8] for n in ("done", "handed")}
    try:
        while time.time() - started < QUIET - 4:
            time.sleep(0.5)
        if stopped():
            failures.append("closed before the quiet time")
        while time.time() - started < 80 and not want <= set(stopped()):
            time.sleep(0.5)
        print(f"closed after {time.time() - started:.0f}s: {stopped()}")
        time.sleep(15)  # the ones that stay get their chance to go wrong
        if sorted(stopped()) != sorted(want):
            failures.append(f"each finished session is stopped once and nothing else: wanted {sorted(want)}, saw {stopped()}")
    finally:
        app.terminate()
        app.wait(timeout=20)
    print("".join(l for l in open(log_path) if "auto-close" in l))
    if failures:
        print("FAIL  " + "\nFAIL  ".join(failures) + f"\nworld kept at {world}")
        sys.exit(1)
    shutil.rmtree(world)
    print("auto-close check: all passed")


if __name__ == "__main__":
    main()
