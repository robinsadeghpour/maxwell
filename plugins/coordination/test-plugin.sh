#!/bin/bash
# Plugin tests: a pretend Maxwell talks JSON-RPC to a built `mx plugin`, on an invented world.
#     bash plugins/coordination/test-plugin.sh /absolute/path/to/mx
set -u
mx="${1:?usage: test-plugin.sh /absolute/path/to/mx}"
[[ "$mx" == /* && -x "$mx" ]] || { echo "not an executable, absolute path: $mx" >&2; exit 2; }
here="$(cd "$(dirname "$0")" && pwd -P)"

box="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/mx-plugin.XXXXXX")" && pwd -P)"
trap 'rm -rf "$box"' EXIT
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
unset GIT_DIR GIT_WORK_TREE GIT_COMMON_DIR GIT_INDEX_FILE CODEX_THREAD_ID CLAUDE_CODE_SESSION_ID MX_AGENT_ID
mkdir -p "$box/work" "$box/home" "$box/loose" || exit 2
git init -q "$box/work/orchard" && git init -q "$box/work/harbor" && git init -q "$box/home/orchard" \
  && git -C "$box/work/orchard" -c user.name=Test -c user.email=test@example.invalid commit -q --allow-empty -m start \
  && git -C "$box/work/orchard" worktree add -q "$box/work/pear" -b pear \
  && ln -s "$box/work/harbor" "$box/work/orchard/quay" || exit 2

# Each scenario is one script between these two, with a board of its own, so all run at the same time.
scenario() { cat >"$box/scenarios/$1.py"; }
mkdir "$box/scenarios" "$box/state" || exit 2

cat >"$box/before.py" <<'PYTHON'
import json, os, queue, sqlite3, subprocess, sys, threading, time

mx, box, here, scenario = sys.argv[1:5]
orchard, pear, harbor, other_orchard = (f"{box}/{p}" for p in ("work/orchard", "work/pear", "work/harbor", "home/orchard"))
state = os.environ["MX_COORD_HOME"] = f"{box}/state/{scenario}"
passed, failed = 0, 0


def check(name, ok, detail=""):
    global passed, failed
    if ok:
        passed += 1
    else:
        failed += 1
        print(f"FAIL {name}: {detail}", file=sys.stderr)


def database():
    return state + "/coordination.sqlite"


def run(folder, *arguments, stdin=""):
    done = subprocess.run([mx, *arguments], cwd=folder, input=stdin, capture_output=True, text=True)
    assert done.returncode == 0, (arguments, done.stderr)
    return done.stdout


def claim(folder, session, *paths, summary=None):
    run(folder, "claim", "--id", session, *(["--summary", summary] if summary is not None else []), "--", *paths)


def hook(agent, session, folder, event, **fields):
    run(folder, "hook", agent, stdin=json.dumps({"session_id": session, "cwd": folder, "hook_event_name": event, **fields}))


def claude_edits(session, folder, file):
    hook("claude", session, folder, "PreToolUse", tool_name="Edit", tool_input={"file_path": f"{folder}/{file}"})


def codex_edits(session, folder, file):
    patch = f"*** Begin Patch\n*** Update File: {file}\n@@\n+x\n*** End Patch"
    hook("codex", session, folder, "PreToolUse", tool_name="apply_patch", tool_input={"command": patch})


def row(folder, session):
    return next((m for m in json.loads(run(folder, "who", "--json"))["members"] if m["id"] == session), None)


def backdate(session, seconds):
    with sqlite3.connect(database()) as db:
        db.execute("UPDATE members SET updated = ? WHERE id = ?", (time.time() - seconds, session))
    db.close()


def backdate_claim(session, path, seconds):
    with sqlite3.connect(database()) as db:
        db.execute("UPDATE claims SET updated = ? WHERE id = ? AND path = ?", (time.time() - seconds, session, path))
    db.close()


def session(id, folder, title, phase="working", ago=0, **more):
    at = time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(time.time() - ago))
    return {"id": id, "name": id, "title": title, "project": "Invented", "account": {"id": "a", "name": "a"}, "cwd": folder,
            "branch": None, "group": phase, "phase": phase, "question": None, "lastMessage": "SECRETMESSAGE", "lastEventAt": at,
            "startedAt": at, "transcriptPath": "/none/SECRETTRANSCRIPT.jsonl", "pr": None, "repo": None, **more}


class Maxwell:
    """Maxwell's side of the wire: remembers the last thing the plugin said about everything."""

    def __init__(self, sessions=None):
        self.process = subprocess.Popen([mx, "plugin"], cwd=here, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
        self.inbox, self.notes, self.panel, self.count, self.status = queue.Queue(), {}, None, None, None
        self.replies, self.heard, self.next = {}, 0, 0
        threading.Thread(target=lambda: [self.inbox.put(line) for line in self.process.stdout], daemon=True).start()
        check("initialize is answered", self.ask("initialize", {"protocol": 1, "settings": {}}).get("result") == {})
        if sessions is not None:
            self.tell(sessions, full=True)
            self.until("the first panel arrives", lambda: self.panel)
            self.refresh()

    def send(self, message):
        self.process.stdin.write(json.dumps({"jsonrpc": "2.0", **message}) + "\n")
        self.process.stdin.flush()

    def tell(self, sessions=(), removed=(), full=False):
        self.send({"method": "sessions/changed", "params": {"full": full, "sessions": list(sessions), "removed": list(removed)}})

    def ask(self, method, params=None):
        self.next += 1
        id = self.next
        self.send({"id": id, "method": method, "params": params or {}})
        self.until(f"{method} is answered", lambda: id in self.replies)
        return self.replies.get(id, {})

    def refresh(self):
        """Also a barrier: once answered, everything said before has been dealt with."""
        return self.ask("action/run", {"action": "refresh", "session": None, "item": None})

    def listen(self, timeout):
        try:
            message = json.loads(self.inbox.get(timeout=timeout))
        except queue.Empty:
            return False
        self.heard += 1
        params = message.get("params", {})
        if "method" not in message:
            self.replies[message["id"]] = message
        elif message["method"] == "session/annotate":
            self.notes[params["session"]] = params if params.get("badges") else None
        elif message["method"] == "panel/set":
            self.panel, self.count = params["view"], params["count"]
        elif message["method"] == "status":
            self.status = params["state"]
        return True

    def until(self, name, met, seconds=10):
        deadline = time.time() + seconds
        while not met() and time.time() < deadline:
            self.listen(max(0.01, deadline - time.time()))
        check(name, met(), f"panel {json.dumps(self.panel)}, notes {self.notes}")

    def rows(self, section):
        return next((s["rows"] for s in (self.panel or {}).get("sections", []) if s["title"] == section), [])

    def overlaps(self):
        return next((s["rows"] for s in (self.panel or {}).get("sections", []) if s["title"].startswith("Overlaps")), [])

    def badge(self, session):
        return ((self.notes.get(session) or {}).get("badges") or [{}])[0]

    def stop(self):
        reply = self.ask("shutdown")
        check("shutdown is answered with null", "result" in reply and reply["result"] is None, reply)
        check("and the program ends", self.process.wait(timeout=5) == 0)
        return self.process.stderr.read()


maya = session("s-maya", orchard, "SECRETTITLE Billing totals", branch="maya/totals")
quiet = session("s-quiet", orchard, "Reading along", "yourTurn", ago=5)
boats = session("s-boats", harbor, "Boat list")
PYTHON

cat >"$box/after.py" <<'PYTHON'

# --- Nothing private is kept ---
kept = b"".join(open(f"{state}/{file}", "rb").read() for file in os.listdir(state))
check("titles, messages and transcripts stay off the board", b"SECRET" not in kept and b"Boat list" not in kept)

print(f"plugin, {scenario}: {passed} passed, {failed} failed")
sys.exit(failed != 0)
PYTHON

scenario working-together <<'PYTHON'
# --- The manifest ---
manifest = json.load(open(f"{here}/plugin.json"))
check("manifest", manifest["protocol"] == 1 and manifest["run"] == ["./mx", "plugin"] and os.path.exists(f"{here}/{manifest['icon']}"))

# --- Open sessions are not a conflict ---
app = Maxwell([maya, quiet, boats, session("s-loose", f"{box}/loose", "Notes"), session("s-old", orchard, "Closed one", group="recentlyClosed")])
check("sessions show in their own repository", [r["session"] for r in app.rows("orchard")] == ["s-maya"] and [r["session"] for r in app.rows("harbor")] == ["s-boats"], app.panel)
check("nothing overlaps", app.count == 0 and not app.overlaps() and not any(app.notes.values()), app.panel)
check("status is ok", app.status == "ok", app.status)
found = row(orchard, "s-maya")
check("a working session is on the board under its own id", found and (found["tool"], found["phase"], found["summary"], found["paths"]) == ("claude", "working", "maya/totals", []), found)
check("an open or closed one is not", row(orchard, "s-quiet") is None and row(orchard, "s-old") is None)

# --- Claims from outside Maxwell arrive by themselves ---
claude_edits("s-maya", orchard, "src/total.txt")
codex_edits("c-one", pear, "src/total.txt")
app.until("an overlap across worktrees shows without asking", lambda: app.count == 1 and app.badge("s-maya"))
check("the badge names the file and warns", app.badge("s-maya").get("text") == "overlap · total.txt" and app.badge("s-maya").get("tone") == "warn", app.notes)
check("and says who", app.notes["s-maya"]["fields"] == [{"label": "Codex (working)", "value": "src/total.txt"}], app.notes)
check("it never blocks closing", "checks" not in app.notes["s-maya"])
top = app.overlaps()[0]
check("the overlap leads the panel", top["title"] == "src/total.txt" and top["session"] == "s-maya" and top["badge"] == {"text": "2 working", "tone": "warn"} and "Codex" in top["subtitle"], top)
outside = next((r for r in app.rows("orchard") if "session" not in r), {})
check("the other tool is listed too", outside.get("title") == "Codex" and outside.get("status") == "inSession" and outside.get("subtitle") == "Codex, outside Maxwell · src/total.txt", outside)

# --- The same path elsewhere, and a link that leads there ---
claude_edits("s-boats", harbor, "src/total.txt")
app.until("another repository's claim shows there", lambda: app.rows("harbor") and "src/total.txt" in app.rows("harbor")[0]["subtitle"])
check("the same path in another repository is no overlap", app.count == 1 and not app.badge("s-boats"), app.panel)
app.tell([session("s-link", f"{orchard}/quay", "Through a link")])
app.until("a linked folder belongs to the repository it leads to", lambda: any(r.get("session") == "s-link" for r in app.rows("harbor")))
app.tell(removed=["s-link"])

# --- Old claims stay old ---
backdate("s-maya", 3000)
backdate("c-one", 3000)
before = row(orchard, "s-maya")["updated"]
app.tell([{**boats, "title": "Boat list, sorted"}])
app.refresh()
check("another session's change doesn't refresh a claim", row(orchard, "s-maya")["updated"] == before)
app.tell([{**maya, "title": "SECRETTITLE again", "group": "working"}])
app.refresh()
check("nor does the same activity sent again", row(orchard, "s-maya")["updated"] == before)
app.tell([{**maya, "lastEventAt": session("x", "", "", ago=1800)["lastEventAt"], "phase": "yourTurn"}])
app.refresh()
check("nor does old activity read late", row(orchard, "s-maya")["updated"] == before)
app.stop()
app = Maxwell([maya, quiet, boats])
app.refresh()
check("nor does a restart", row(orchard, "s-maya")["updated"] == before and row(orchard, "c-one")["updated"] <= before + 1)
check("a restart shows the overlap again", app.count == 1 and app.badge("s-maya").get("tone") == "warn", app.panel)

# --- Real activity ---
app.tell([session("s-maya", orchard, "Billing totals", "yourTurn", branch="maya/totals")])
app.refresh()
found = row(orchard, "s-maya")
check("a finished turn is idle and keeps its claims", found["phase"] == "idle" and found["paths"] == ["src/total.txt"] and found["updated"] > before, found)
check("one of the two still works", app.overlaps()[0]["badge"] == {"text": "1 working", "tone": "warn"}, app.overlaps())
hook("codex", "c-one", pear, "Stop")
app.until("two idle holders are listed quietly", lambda: app.count == 0 and app.badge("s-maya").get("tone") == "neutral")
app.tell([session("s-maya", orchard, "Billing totals", "needsYou")])
app.until("a question is shown as one", lambda: any(r.get("status") == "needsYou" for r in app.rows("orchard")))

# --- Sessions that go ---
app.tell(removed=["s-maya"])
app.refresh()
found = row(orchard, "s-maya")
check("claims made by its hook are not erased", found and found["paths"] == ["src/total.txt"], found)
gone = next((r for r in app.rows("orchard") if r["title"] == "Billing totals"), {})
check("a session that ended is shown as closed", gone.get("subtitle", "").startswith("Closed") and "session" not in gone and "status" not in gone, gone)
check("and isn't counted as working", app.count == 0, app.panel)
run(orchard, "done", "--id", "c-one")
app.until("a released claim ends the overlap", lambda: not app.overlaps())

app.tell([session("s-brief", orchard, "Brief", branch="brief"), session("s-noted", orchard, "Noted", branch="noted")])
app.refresh()
claim(orchard, "s-noted", summary="Waiting for the harvest list")
app.tell(removed=["s-brief", "s-noted"])
app.refresh()
check("a row only the plugin made goes with its session", row(orchard, "s-brief") is None)
found = row(orchard, "s-noted")
check("one somebody wrote on stays", found and found["summary"] == "Waiting for the harvest list", found)
app.tell([session("s-noted", orchard, "Noted", branch="noted")])
app.refresh()
check("and keeps its words when the session is back", row(orchard, "s-noted")["summary"] == "Waiting for the harvest list")

# --- A session in Maxwell overlapping another, one holding the folder ---
app.tell([session("s-ada", other_orchard, "Ada"), session("s-ben", other_orchard, "Ben")])
claude_edits("s-ada", other_orchard, "docs/a.txt")
claude_edits("s-ada", other_orchard, "docs/b.txt")
os.makedirs(f"{other_orchard}/docs", exist_ok=True)
claim(other_orchard, "s-ben", "docs")
app.until("both sessions get the badge", lambda: app.badge("s-ada") and app.badge("s-ben").get("text") == "overlap · a.txt +1")
app.refresh()
check("as one overlap", app.count == 1 and app.overlaps()[0]["title"] == "docs/a.txt +1", app.overlaps())
check("repositories with one name are told apart", app.rows("home/orchard") and app.rows("work/orchard"), app.panel)

# --- Text from other programs ---
claim(orchard, "c-odd", "src/odd.txt", summary="one\ntwo\u202e " + "x" * 190)
app.until("another program's words show", lambda: any(r["title"].startswith("one two") for r in app.rows("work/orchard")))
odd = next((r for r in app.rows("work/orchard") if r["title"].startswith("one two")), {"title": "\n"})
check("on one short clean line", "\n" not in odd["title"] and "\u202e" not in odd["title"] and len(odd["title"]) <= 80, odd)

# --- Quiet when nothing happens, two Maxwells included ---
twin = Maxwell([maya])
app.refresh(), twin.refresh()
while app.listen(1) or twin.listen(1):
    pass
heard, touched = (app.heard, twin.heard), os.stat(database()).st_ctime_ns
app.listen(1.5), twin.listen(1.5)
check("two running plugins don't wake each other", (app.heard, twin.heard) == heard and os.stat(database()).st_ctime_ns == touched)
twin.stop()

# --- Requests ---
check("refresh says what it found", app.refresh().get("result", {}).get("message") == "1 overlap with someone working in it.")
check("an unknown action fails", "error" in app.ask("action/run", {"action": "erase", "session": None, "item": None}))
check("an unknown request fails", app.ask("no/such").get("error", {}).get("code") == -32601)

# --- A board deleted to start again ---
os.remove(database())
app.until("a deleted board empties the panel's overlaps", lambda: app.count == 0 and not app.overlaps())
claude_edits("s-ada", other_orchard, "docs/a.txt")
claim(other_orchard, "s-ben", "docs")
app.until("and the new one is followed", lambda: app.count == 1)
errors = app.stop()
check("nothing went wrong on the way", errors == "", errors)
PYTHON

scenario damaged-board <<'PYTHON'
# --- A board it can't read ---
os.makedirs(state)
with open(database(), "w") as file:
    file.write("not a database " * 100)
app = Maxwell([maya])
check("a damaged board is said, with a way on", app.status == "error" and app.panel["type"] == "empty" and "damaged" in app.panel["body"] and app.panel["action"]["action"] == "refresh", app.panel)
os.remove(database())
check("refresh recovers", "result" in app.refresh() and app.status == "ok", app.status)
app.stop()
PYTHON

scenario lapsing-session <<'PYTHON'
# --- Claims that lapse with nobody writing ---
app = Maxwell([session("s-ada", orchard, "Ada", "yourTurn", ago=900)])
check("an empty board says so", app.panel["type"] == "empty", app.panel)
claim(orchard, "c-one", "src/total.txt")
app.until("a claim shows", lambda: app.rows("orchard"))
backdate("c-one", 2 * 3600 - 3)
app.until("and goes when its two hours are up", lambda: app.panel["type"] == "empty", seconds=12)
app.stop()
PYTHON

scenario lapsing-claim <<'PYTHON'
# --- One claim lapses while its session stays ---
codex_edits("c-one", harbor, "src/old.txt")
codex_edits("c-one", harbor, "src/new.txt")
backdate_claim("c-one", "src/old.txt", 2 * 3600 - 4)
app = Maxwell([])
app.until("an old claim shows until its time", lambda: app.rows("harbor") and "src/old.txt" in app.rows("harbor")[0]["subtitle"])
app.until("and goes by itself, the session and its newer claim staying",
          lambda: app.rows("harbor") and app.rows("harbor")[0]["subtitle"] == "Codex, outside Maxwell · src/new.txt", seconds=12)
app.stop()
PYTHON

scenario several-repositories <<'PYTHON'
# --- Only Codex, in repositories Maxwell has no session in ---
codex_edits("c-one", orchard, "src/total.txt")
codex_edits("c-two", pear, "src/total.txt")
app = Maxwell([])
check("the board shows with no session in Maxwell", [r["title"] for r in app.rows("orchard")] == ["Codex", "Codex"], app.panel)
check("with its overlap, and nobody to badge", app.count == 1 and "session" not in app.overlaps()[0] and not any(app.notes.values()), (app.panel, app.notes))
codex_edits("c-three", harbor, "src/boats.txt")
app.until("a repository that joins later shows by itself", lambda: app.rows("harbor"))
app.tell([session("s-ada", other_orchard, "Ada")])
app.until("beside the first session Maxwell gets", lambda: app.rows("home/orchard") and app.rows("work/orchard") and app.rows("harbor"))
run(harbor, "done", "--id", "c-three")
app.until("and goes with its last agent", lambda: not app.rows("harbor"))

# --- A session that moves to another repository ---
app.tell(removed=["s-ada"])
app.tell([session("s-maya", orchard, "Billing totals")])
claude_edits("s-maya", orchard, "src/total.txt")
app.until("it overlaps where it starts", lambda: app.badge("s-maya") and len(app.rows("orchard")) == 3)
app.tell([session("s-maya", harbor, "Billing totals")])
app.until("it shows where it went", lambda: any(r.get("session") == "s-maya" for r in app.rows("harbor")))
app.refresh()
left = next((r for r in app.rows("orchard") if r.get("session") == "s-maya"), {})
check("and is still itself where it holds files", left.get("title") == "Billing totals" and left.get("subtitle") == "src/total.txt" and len(app.rows("orchard")) == 3, app.panel)
check("with its badge", app.badge("s-maya").get("text") == "overlap · total.txt", app.notes)

# --- One session overlapping in two repositories ---
claude_edits("s-maya", harbor, "src/boats.txt")
codex_edits("c-three", harbor, "src/boats.txt")
app.until("both overlaps are in its one badge", lambda: app.badge("s-maya").get("text") == "overlap · boats.txt +1")
check("each naming its repository", [f["value"] for f in app.notes["s-maya"]["fields"]] == ["harbor: src/boats.txt", "orchard: src/total.txt"], app.notes)
app.refresh()
ids = [r["id"] for s in app.panel["sections"] for r in s["rows"]]
check("and every row has its own id", app.count == 2 and len(ids) == len(set(ids)), ids)
while app.listen(1):
    pass
heard = app.heard
for _ in range(5):
    app.refresh()
check("reading again says nothing new", app.heard == heard + 5, app.heard - heard)
run(harbor, "done", "--id", "c-three")
app.until("one overlap ending leaves the other's badge", lambda: app.badge("s-maya").get("text") == "overlap · total.txt")
check("which needs no repository name", [f["value"] for f in app.notes["s-maya"]["fields"]] == ["src/total.txt"], app.notes)
app.tell(removed=["s-maya"])
app.refresh()
check("a session that ends is closed in both", all(any(r["subtitle"].startswith("Closed") for r in app.rows(name)) for name in ("orchard", "harbor")), app.panel)
app.stop()
PYTHON

scenario moving-without-files <<'PYTHON'
# --- Moving without having claimed anything ---
app = Maxwell([session("s-ben", orchard, "Ben")])
hook("claude", "s-ben", orchard, "UserPromptSubmit", prompt="hello")
app.tell([session("s-ben", harbor, "Ben")])
app.until("a session without files shows only where it is", lambda: app.rows("harbor") and not app.rows("orchard"))
app.stop()
PYTHON

names=() runs=() failed=0
for file in "$box"/scenarios/*.py; do
  name="$(basename "$file" .py)"
  cat "$box/before.py" "$file" "$box/after.py" >"$box/$name.py"
  python3 -I "$box/$name.py" "$mx" "$box" "$here" "$name" >"$box/$name.log" 2>&1 &
  names+=("$name") runs+=("$!")
done
for i in "${!names[@]}"; do
  wait "${runs[$i]}" || failed=1
  cat "$box/${names[$i]}.log"
done
exit "$failed"
