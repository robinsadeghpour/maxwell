#!/bin/bash
# Hook adapter tests: synthetic Claude Code and Codex payloads against a built mx.
#     bash tests/test-hooks.sh /absolute/path/to/mx
set -u
mx="${1:?usage: test-hooks.sh /absolute/path/to/mx}"
[[ "$mx" == /* && -x "$mx" ]] || { echo "not an executable, absolute path: $mx" >&2; exit 2; }

box="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/mx-hooks.XXXXXX")" && pwd -P)"
trap 'rm -rf "$box"' EXIT
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
unset GIT_DIR GIT_WORK_TREE GIT_COMMON_DIR GIT_INDEX_FILE
repo="$box/orchard repo"
tree="$box/pear tree"
other="$box/other"
mkdir -p "$repo/src/deep" "$box/outside" || exit 2
touch "$repo/src/apple.txt"
git init -q "$repo" && git init -q "$other" \
  && git -C "$repo" -c user.name=Test -c user.email=test@example.invalid commit -q --allow-empty -m start \
  && git -C "$repo" worktree add -q "$tree" -b pear && mkdir -p "$tree/src" \
  && git -C "$repo" worktree add -q "$repo/.trees/fig" -b fig || exit 2

passed=0 failed=0 n=0
ok() { passed=$((passed + 1)); }
bad() { failed=$((failed + 1)); echo "FAIL $1${2:+: $2}" >&2; }

# Each test starts with an empty board.
fresh() { n=$((n + 1)); export MX_COORD_HOME="$box/state-$n"; }
sql() { sqlite3 "$MX_COORD_HOME/coordination.sqlite" "$1"; }
now="CAST(strftime('%s', 'now') AS INTEGER)" # SQLite before 3.38 has no unixepoch()
# mode <path>: its permissions, as in 700. macOS and GNU stat are asked in different ways.
mode() { if [[ "$(uname)" == Darwin ]]; then stat -f %Lp "$1"; else stat -c %a "$1"; fi; }
is() { [[ "$2" == "$3" ]] && ok || bad "$1" "expected '$3', got '$2'"; }

# hook <claude|codex> <payload>: output in $out, exit code and stderr are always checked.
hook() {
  out="$(printf '%s' "$2" | "$mx" hook "$1" 2>"$box/err")"
  local code=$?
  [[ $code == 0 && ! -s "$box/err" ]] || bad "$1 hook failed open" "exit $code, stderr: $(cat "$box/err")"
}
# event <agent> <session> <cwd> <event> [more fields]
event() { hook "$1" "{\"session_id\":\"$2\",\"transcript_path\":\"/none\",\"cwd\":\"$3\",\"hook_event_name\":\"$4\"${5:+,$5}}"; }
# edit <session> <cwd> <file>
edit() { event claude "$1" "$2" PreToolUse "\"tool_name\":\"Edit\",\"tool_use_id\":\"t1\",\"tool_input\":{\"file_path\":\"$3\",\"old_string\":\"SECRETOLD\",\"new_string\":\"SECRETNEW\"}"; }
# patch <session> <cwd> <JSON-escaped patch body>
patch() { event codex "$1" "$2" PreToolUse "\"turn_id\":\"u1\",\"tool_name\":\"apply_patch\",\"tool_use_id\":\"t1\",\"tool_input\":{\"command\":\"*** Begin Patch\\n$3\\n*** End Patch\"}"; }

quiet() { [[ -z "$out" ]] && ok || bad "$1" "expected no output, got: $out"; }
warns() { # <name> <text the advice must hold>...
  local name="$1"; shift
  local context
  context="$(printf '%s' "$out" | python3 -I -c '
import json, sys
hook = json.load(sys.stdin)
assert list(hook) == ["hookSpecificOutput"], hook
inner = hook["hookSpecificOutput"]
assert sorted(inner) == ["additionalContext", "hookEventName"] and inner["hookEventName"] == "PreToolUse", inner
print(inner["additionalContext"])' 2>/dev/null)" || { bad "$name" "not advice: $out"; return; }
  for text in "$@"; do [[ "$context" == *"$text"* ]] || { bad "$name" "no '$text' in: $context"; return; }; done
  ok
}

# on_board <name> <session> <"tool phase paths"> [repository]: what mx who says of it, "" when it isn't listed.
on_board() {
  local found
  found="$(cd "${4:-$repo}" && "$mx" who --json | python3 -I -c '
import json, sys
for m in json.load(sys.stdin)["members"]:
    if m["id"] == sys.argv[1]:
        print(m["tool"], m["phase"], ",".join(m["paths"]) or "-")' "$2")"
  [[ "$found" == "$3" ]] && ok || bad "$1" "expected '$3', got '$found'"
}

# --- Claude Code edits ---
fresh
edit s-one "$repo" "$repo/src/apple.txt"; quiet "first claim"
edit s-one "$repo" "$repo/src/apple.txt"; quiet "own claim"
edit s-two "$repo" "$repo/src/apple.txt"; warns "same file" '"src/apple.txt"' s-one
edit s-two "$repo" "$repo/src/apple.txt.bak"; quiet "a longer name is another file"
edit s-two "$repo/src/deep" "../apple.txt"; warns "relative to a nested cwd" '"src/apple.txt"'
edit s-two "$tree" "$tree/src/apple.txt"; warns "same file in a linked worktree" s-one
edit s-two "$repo" "$repo/.trees/fig/src/apple.txt"; warns "a worktree inside the checkout" '"src/apple.txt"' s-one
edit s-two "$repo" "$tree/src/apple.txt"; warns "another worktree's file from here" '"src/apple.txt"' s-one
edit s-two "$other" "$other/src/apple.txt"; quiet "same name in another repository"
edit s-two "$repo" "$box/outside/apple.txt"; quiet "outside the repository"
edit s-two "$box/outside" "$box/outside/apple.txt"; quiet "no repository"
edit s-two "$repo/gone" "$repo/src/apple.txt"; warns "cwd was deleted, the file's repository counts" '"orchard repo/src/apple.txt"' s-one

fresh
event claude s-one "$repo" PreToolUse "\"tool_name\":\"Write\",\"tool_input\":{\"file_path\":\"$repo/new dir/a b/fresh file.txt\",\"content\":\"SECRETBODY\"}"; quiet "new file"
event claude s-two "$repo" PreToolUse "\"tool_name\":\"MultiEdit\",\"tool_input\":{\"file_path\":\"$repo/new dir/a b/fresh file.txt\",\"edits\":[]}"; warns "Write then MultiEdit, spaces" '"new dir/a b/fresh file.txt"' s-one
event claude s-one "$repo" PreToolUse "\"tool_name\":\"NotebookEdit\",\"tool_input\":{\"notebook_path\":\"$repo/plot.ipynb\",\"new_source\":\"SECRETCELL\"}"; quiet "notebook"
edit s-two "$repo" "$repo/plot.ipynb"; warns "notebook claimed" s-one
event claude s-one "$repo" PostToolUse "\"tool_name\":\"Write\",\"tool_input\":{\"file_path\":\"$repo/x.txt\"},\"tool_response\":{\"type\":\"update\",\"filePath\":\"$repo/actual.txt\",\"content\":\"SECRETRESULT\"}"; quiet "after an edit"
edit s-two "$repo" "$repo/actual.txt"; warns "the path the tool reports is claimed" s-one
event claude s-two "$repo" PostToolUse "\"tool_name\":\"Edit\",\"tool_input\":{\"file_path\":\"$repo/actual.txt\"},\"tool_response\":{}"; quiet "no advice after the edit"

# --- Reads and shell commands never claim ---
fresh
event claude s-one "$repo" PreToolUse "\"tool_name\":\"Read\",\"tool_input\":{\"file_path\":\"$repo/src/apple.txt\"}"; quiet "read"
event claude s-one "$repo" PreToolUse "\"tool_name\":\"Bash\",\"tool_input\":{\"command\":\"echo x > src/apple.txt\"}"; quiet "Claude shell"
event codex s-one "$repo" PreToolUse "\"tool_name\":\"Bash\",\"tool_input\":{\"command\":\"*** Begin Patch\\n*** Update File: src/apple.txt\\n*** End Patch\"}"; quiet "Codex shell"
on_board "a read puts nobody on the board" s-one ""
edit s-two "$repo" "$repo/src/apple.txt"; quiet "nothing was claimed"

# --- Codex patches ---
fresh
patch c-one "$repo/src" "*** Add File: made here.txt\\n+*** Delete File: quoted.txt\\n+SECRETLINE\\n*** Update File: old name.txt\\n*** Move to: deep/new name.txt\\n@@\\n *** Update File: context.txt\\n-a\\n+b\\n*** Delete File: ../dropped.txt"; quiet "a patch's claims"
for file in "src/made here.txt" "src/old name.txt" "src/deep/new name.txt" "dropped.txt"; do
  edit s-two "$repo" "$repo/$file"; warns "patch claims $file" "\"$file\"" c-one
done
for file in src/quoted.txt src/context.txt; do edit s-two "$repo" "$repo/$file"; quiet "patch text names $file"; done
patch c-two "$tree" "*** Update File: src/old name.txt\\n@@\\n+x\\n*** Update File: src/free.txt\\n@@\\n+x"; warns "patch overlap from a worktree" '"src/old name.txt"' c-one s-two
[[ "$out" != *free.txt* ]] && ok || bad "only the shared files are named" "$out"

fresh
event codex c-one "$repo" PreToolUse "\"tool_name\":\"apply_patch\",\"tool_input\":{\"input\":\"*** Begin Patch\\r\\n*** Update File: crlf.txt\\r\\n@@\\r\\n+x\\r\\n*** End Patch\\r\\n\"}"
event codex c-one "$repo" PreToolUse "\"tool_name\":\"apply_patch\",\"tool_input\":\"*** Begin Patch\\n*** Delete File: bare.txt\\n*** End Patch\""
event codex c-one "$repo" PreToolUse "\"tool_name\":\"apply_patch\",\"tool_input\":{\"command\":[\"apply_patch\",\"*** Begin Patch\\n*** Add File: listed.txt\\n+x\\n*** End Patch\"]}"
event codex c-one "$repo" PostToolUse "\"tool_name\":\"apply_patch\",\"tool_input\":{},\"tool_response\":{\"changes\":{\"$repo/mapped.txt\":{\"type\":\"update\",\"unified_diff\":\"SECRETDIFF\",\"move_path\":\"$repo/mapped to.txt\"}}}"
event codex c-one "$repo" PreToolUse "\"tool_name\":\"apply_patch\",\"tool_input\":{\"changes\":{\"tagged.txt\":{\"update\":{\"unified_diff\":\"\",\"move_path\":\"tagged to.txt\"}}}}"
event codex c-one "$repo" PreToolUse "\"tool_name\":\"apply_patch\",\"tool_input\":{\"changes\":[{\"path\":\"array.txt\",\"kind\":{\"type\":\"update\",\"move_path\":\"array to.txt\"},\"diff\":\"SECRETDIFF\"}]}"
event codex c-one "$repo" PostToolUse "\"tool_name\":\"apply_patch\",\"tool_input\":{\"command\":\"\"},\"tool_response\":\"Success. Updated the following files:\\nM said.txt\""
for file in crlf.txt bare.txt listed.txt mapped.txt "mapped to.txt" tagged.txt "tagged to.txt" array.txt "array to.txt"; do
  edit s-two "$repo" "$repo/$file"; warns "Codex format naming $file" "\"$file\"" c-one
done
edit s-two "$repo" "$repo/said.txt"; quiet "tool output text is not read"

# --- A session's life ---
fresh
event claude s-one "$repo" SessionStart '"source":"startup"'; quiet "start"
on_board "a new session is idle" s-one "claude idle -"
event claude s-one "$repo" UserPromptSubmit '"prompt":"SECRETPROMPT"'; quiet "prompt"
on_board "a prompt starts work" s-one "claude working -"
edit s-one "$repo" "$repo/src/apple.txt"
event claude s-one "$repo" SessionStart '"source":"compact"'; quiet "compaction"
on_board "compaction changes nothing" s-one "claude working src/apple.txt"
event claude s-one "$repo" Stop '"stop_hook_active":false,"last_assistant_message":"SECRETREPLY"'; quiet "stop"
on_board "a finished turn is idle and keeps its claims" s-one "claude idle src/apple.txt"
event codex c-one "$repo/src" SessionStart '"source":"startup"'; quiet "Codex start"
event codex c-one "$repo/src" UserPromptSubmit '"turn_id":"u1","prompt":"SECRETPROMPT"'; quiet "Codex prompt"
on_board "Codex works, from a nested cwd" c-one "codex working -"
event codex c-one "$repo" Stop '"turn_id":"u1","stop_hook_active":false'; quiet "Codex stop"
on_board "Codex finished its turn" c-one "codex idle -"
event claude s-err "$repo" UserPromptSubmit
event claude s-err "$repo" StopFailure '"error":"rate_limit"'
on_board "a turn that failed is idle" s-err "claude idle -"
edit s-two "$repo" "$repo/src/apple.txt"; warns "claims outlive the turn" s-one
event claude s-one "$repo" SessionEnd '"reason":"other"'; quiet "end"
on_board "an ended session leaves the board" s-one ""
edit s-three "$repo" "$repo/src/apple.txt"; warns "only sessions still here" s-two
[[ "$out" != *s-one* ]] && ok || bad "an ended session is gone" "$out"

# --- Files in several repositories ---
fresh
edit s-one "$repo" "$repo/src/apple.txt"
edit s-one "$repo" "$other/plum.txt"; quiet "a claim in another repository"
on_board "each repository holds only its own claims" s-one "claude working src/apple.txt"
on_board "and the other its own" s-one "claude working plum.txt" "$other"
edit s-two "$box/outside" "$other/plum.txt"; warns "cwd outside git, the file's repository counts" '"other/plum.txt"' s-one
on_board "nothing in the repository it didn't touch" s-two ""
edit s-two "$other" "$other/src/apple.txt"; quiet "a claim elsewhere on the same name"
patch c-one "$box/outside" "*** Update File: $repo/src/apple.txt\\n@@\\n+x\\n*** Update File: $other/plum.txt\\n@@\\n+x\\n*** Update File: $other/apple.txt\\n@@\\n+x\\n*** Update File: loose.txt\\n@@\\n+x"
warns "one patch, two repositories" '"orchard repo/src/apple.txt" (session s-one)' '"other/plum.txt" (session s-one, s-two)'
[[ "$out" != *other/apple.txt* && "$out" != *loose* ]] && ok || bad "only real overlaps are named" "$out"
on_board "a patch's files, sorted by repository" c-one "codex working src/apple.txt"
on_board "a patch's files in the other" c-one "codex working apple.txt,plum.txt" "$other"
(cd "$other" && "$mx" claim --id s-all --summary "QUIETSUMMARY" . >/dev/null)
edit s-two "$repo" "$repo/src/apple.txt"; [[ "$out" != *s-all* ]] && ok || bad "a whole-repository claim stays in its repository" "$out"
patch c-one "$repo" "*** Update File: src/apple.txt\\n@@\\n+x\\n*** Update File: $other/new.txt\\n@@\\n+x"
warns "own repository and another" '"src/apple.txt" (session s-one, s-two)' '"other/new.txt" (session s-all)'
[[ "$out" != *QUIETSUMMARY* ]] && ok || bad "no summary is passed on" "$out"
sql "DELETE FROM members WHERE id = 's-all'; DELETE FROM claims WHERE id = 's-all'"

event claude s-one "$repo" Stop
on_board "a finished turn is idle here" s-one "claude idle src/apple.txt"
on_board "and in the other repository" s-one "claude idle plum.txt" "$other"
on_board "but nobody else is" c-one "codex working apple.txt,new.txt,plum.txt" "$other"
edit s-one "$repo" "$other/plum.txt"
event claude s-one "$box/outside" StopFailure '"error":"rate_limit"'; quiet "stop outside git"
on_board "a stop outside git counts" s-one "claude idle src/apple.txt"
on_board "in every repository" s-one "claude idle plum.txt" "$other"
event claude s-one "$box/gone" SessionEnd '"reason":"other"'; quiet "end in a deleted folder"
is "an ended session leaves every repository" "$(sql "SELECT (SELECT COUNT(*) FROM members WHERE id = 's-one') + (SELECT COUNT(*) FROM claims WHERE id = 's-one')")" 0
on_board "the others stay" s-two "claude working src/apple.txt"

# --- Links and folders that only look like checkouts ---
fresh
touch "$other/pip.txt"; mkdir -p "$other/seeds" "$box/hollow/.git" "$box/forged"
echo "gitdir: $repo/.git" >"$box/forged/.git"
ln -s "$other" "$repo/way-out"; ln -s "$other/seeds" "$repo/way-in"; ln -s "$other/pip.txt" "$repo/pip.txt"
ln -s "$box/nowhere" "$repo/dangling"; ln -s src "$repo/alias"; ln -s "$repo" "$box/shortcut"
for file in "$repo/way-out/x.txt" "$repo/way-in/x.txt" "$repo/pip.txt" "$repo/dangling" "$repo/dangling/x.txt" \
  "$box/hollow/x.txt" "$box/forged/src/apple.txt" "$box/outside/x.txt"; do
  edit s-one "$box/outside" "$file"; quiet "not claimed: ${file#"$box/"}"
done
[[ ! -e "$MX_COORD_HOME" ]] && ok || bad "files nobody can claim leave no state behind" "$(ls "$MX_COORD_HOME")"
edit s-one "$repo" "$repo/way-out/x.txt"
is "a link out of the checkout claims nothing" "$(sql "SELECT COUNT(*) FROM claims")" 0
edit s-one "$box/hollow" "$repo/alias/apple.txt"; quiet "a link inside the checkout"
edit s-two "$box/outside" "$box/shortcut/src/apple.txt"; warns "a checkout reached through a link" 'src/apple.txt"' s-one
is "both are the same file" "$(sql "SELECT group_concat(DISTINCT path) FROM claims")" src/apple.txt
rm "$repo"/{way-out,way-in,pip.txt,dangling,alias} "$box/shortcut"

# --- Claims lapse on their own ---
fresh
edit s-one "$repo" "$repo/old.txt"; edit s-one "$repo" "$repo/new.txt"
sql "UPDATE claims SET updated = updated - 7201 WHERE path = 'old.txt'"
on_board "a claim two hours old isn't shown" s-one "claude working new.txt"
edit s-two "$repo" "$repo/old.txt"; quiet "nor warned about"
is "and is removed" "$(sql "SELECT COUNT(*) FROM claims WHERE id = 's-one'")" 1
sql "UPDATE claims SET updated = updated - 7100 WHERE id = 's-one'"
event claude s-one "$repo" UserPromptSubmit; event claude s-one "$repo" Stop
is "a turn without edits renews no claim" "$(sql "SELECT updated < $now - 7000 FROM claims WHERE id = 's-one'")" 1
edit s-one "$repo" "$repo/new.txt"
is "an edit does" "$(sql "SELECT updated > $now - 60 FROM claims WHERE id = 's-one'")" 1

# --- A busy board ---
fresh
edit s-one "$repo" "$repo/src/apple.txt"
python3 -I - "$MX_COORD_HOME/coordination.sqlite" "$box/locked" <<'PY' &
import os, sqlite3, sys, time
board = sqlite3.connect(sys.argv[1], isolation_level=None)
board.execute("BEGIN EXCLUSIVE")
open(sys.argv[2], "w").close()
for _ in range(200):
    if not os.path.exists(sys.argv[2]): break
    time.sleep(0.05)
PY
holder=$!
for ((i = 0; i < 100; i++)); do [[ -e "$box/locked" ]] && break; sleep 0.05; done
began="$(python3 -I -c 'import time; print(int(time.time() * 1000))')"
edit s-two "$repo" "$repo/src/apple.txt"; quiet "a locked board says nothing"
took=$(($(python3 -I -c 'import time; print(int(time.time() * 1000))') - began))
[[ $took -lt 2000 ]] && ok || bad "a locked board doesn't hold up the edit" "$took ms"
rm "$box/locked"; wait "$holder"

# --- A state folder others can open ---
export MX_COORD_HOME="$box/shared folder"; mkdir "$MX_COORD_HOME"; chmod 755 "$MX_COORD_HOME"; touch "$MX_COORD_HOME/notes.txt"
for name in "one with other things in it" "an empty one"; do
  edit s-one "$repo" "$repo/src/apple.txt"; quiet "$name"
  "$mx" who >/dev/null 2>&1 && bad "$name is refused" || ok
  is "$name keeps its permissions" "$(mode "$MX_COORD_HOME")" 755
  [[ ! -e "$MX_COORD_HOME/coordination.sqlite" ]] && ok || bad "$name gets no state"
  rm -f "$MX_COORD_HOME/notes.txt"
done
chmod 700 "$MX_COORD_HOME"; edit s-one "$repo" "$repo/src/apple.txt"
on_board "a private one is used" s-one "claude working src/apple.txt"

# --- Many sessions at once ---
fresh
for ((i = 0; i < 24; i++)); do (edit "p-$i" "$repo" "$repo/busy.txt"; [[ -n "$out" ]] && echo warned >>"$box/parallel") & done; wait
edit s-last "$repo" "$repo/busy.txt"; warns "every parallel claim is kept" "and 21 more"
[[ "$(wc -l <"$box/parallel" | tr -d ' ')" -ge 23 ]] && ok || bad "at most the first of them goes unwarned" "$(wc -l <"$box/parallel")"

# --- Untrusted text ---
fresh
edit s-one "$repo" "$repo/<b>\`run\`</b>.txt"
edit s-two "$repo" "$repo/<b>\`run\`</b>.txt"; warns "markup in a file name" '"?b??run??/b?.txt"' s-one
edit "s one <b>" "$repo" "$repo/src/apple.txt"
edit s-two "$repo" "$repo/src/apple.txt"; quiet "an unsafe session id is not recorded"
edit s-one "$repo" "$repo/two\\nlines.txt"
edit s-two "$repo" "$repo/two\\nlines.txt"; [[ "$out" != *$'\n'*lines* && "$out" != *'\n'* ]] && ok || bad "line break in a file name" "$out"
many=""; for i in 1 2 3 4 5 6 7; do many="$many*** Add File: many/$i.txt\\n+x\\n"; done
patch c-one "$repo" "$many"; patch c-two "$repo" "$many"; warns "a long list is cut" "and 2 more" '"many/5.txt"'

many=""; for ((i = 0; i < 230; i++)); do many="$many*** Add File: bulk/$i.txt\\n+x\\n"; done
patch c-one "$repo" "$many"; quiet "a patch larger than the board takes at once"
edit s-two "$repo" "$repo/bulk/99.txt"; warns "a very large patch is claimed" c-one
patch c-three "$repo" "$many"; warns "and is checked" c-one

# --- Unreadable input fails open ---
fresh
for payload in '' '{' '[]' 'null' '"x"' '{}' '{"session_id":7,"cwd":"/","hook_event_name":"Stop"}' \
  "{\"session_id\":\"s\",\"cwd\":\"relative\",\"hook_event_name\":\"Stop\"}" \
  "{\"session_id\":\"s\",\"cwd\":\"$repo\"}" \
  "{\"session_id\":\"s\",\"cwd\":\"$repo\",\"hook_event_name\":\"SomethingNew\"}" \
  "{\"session_id\":\"s\",\"cwd\":\"$repo\",\"hook_event_name\":\"PreToolUse\",\"tool_name\":\"Edit\",\"tool_input\":[1]}" \
  "{\"session_id\":\"s\",\"cwd\":\"$repo\",\"hook_event_name\":\"PreToolUse\",\"tool_name\":\"Edit\",\"tool_input\":{\"file_path\":\"a\\u0000b\"}}"; do
  hook claude "$payload"; quiet "unreadable for claude: $payload"
  hook codex "$payload"; quiet "unreadable for codex: $payload"
done
edit s-one "$repo" "$repo/src/apple.txt"
# A mistyped agent name may complain, but not with 2: clients read that as "block this edit".
out="$("$mx" hook somebody </dev/null 2>/dev/null)"; code=$?; quiet "unknown agent"
[[ $code != 2 ]] && ok || bad "an unknown agent name never blocks" "exit $code"
MX_COORD_HOME="$repo/src/apple.txt" edit s-two "$repo" "$repo/src/apple.txt"; quiet "no usable board"

# --- Nothing private is kept ---
if grep -rqa SECRET "$box"/state-*; then bad "prompts, contents and output stay out of the board"; else ok; fi

echo "hooks: $passed passed, $failed failed"
[[ $failed == 0 ]]
