#!/bin/bash
# Exercise the exact hook commands a client would run, including a path that needs quoting.
set -euo pipefail
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
base=$(cd "$tmp" && pwd -P)
export CODEX_HOME="$base/codex" CLAUDE_CONFIG_DIR="$base/claude" MX_COORD_HOME="$base/state"
mkdir -p "$CODEX_HOME" "$CLAUDE_CONFIG_DIR" "$base/it's here"
mx="$base/it's here/mx"
cp "$1" "$mx"
git init -q "$base/sample"
cd "$base/sample"
python3 - "$mx" <<'PY'
import os, json, pathlib, sys, subprocess
P = pathlib.Path
mx = sys.argv[1]
def run(*args, ok=True):
    done = subprocess.run([mx,*args], capture_output=True, text=True)
    assert (done.returncode == 0) == ok, (args,done.returncode,done.stderr)

def call(tool, path):
    return {"tool_name":"apply_patch","tool_input":{"command":"*** Begin Patch\n*** Update File: "+path+"\n@@\n-a\n+b\n*** End Patch"}} if tool=="codex" else {"tool_name":"Edit","tool_input":{"file_path":path}}

for tool, file in [("claude", P(os.environ["CLAUDE_CONFIG_DIR"])/"settings.json"),("codex", P(os.environ["CODEX_HOME"])/"hooks.json")]:
    original={"unrelated": True, "hooks":{"PreToolUse":[{"matcher":"Bash","hooks":[{"type":"command","command":"echo hello"}]}]}}
    file.write_text(json.dumps(original))
    run("install-hooks",tool)
    first=file.read_bytes()
    run("install-hooks",tool)
    assert first==file.read_bytes()
    groups=json.loads(first)["hooks"]["PreToolUse"]
    assert len(groups)==2 and groups[0]==original["hooks"]["PreToolUse"][0]
    event=dict(session_id="test-"+tool,cwd=os.getcwd(),hook_event_name="PreToolUse", **call(tool,"src/account.swift"))
    cmd=groups[1]["hooks"][0]["command"]
    reply=subprocess.run(["/bin/sh","-c",cmd],input=json.dumps(event),text=True,check=True,capture_output=True)
    if tool=="codex": assert json.loads(reply.stdout)["hookSpecificOutput"]["additionalContext"]
    else: assert not reply.stdout
    run("uninstall-hooks",tool)
    run("uninstall-hooks",tool)
    assert json.loads(file.read_bytes())==original
    for bad in ['{"x":','{"hooks":3}','{"hooks":{"PreToolUse":false}}']:
        file.write_text(bad)
        run("install-hooks",tool,ok=False)
        assert file.read_text()==bad
    file.unlink()
    run("install-hooks",tool)
    assert file.stat().st_mode & 0o077 == 0
    run("uninstall-hooks",tool)
    assert json.loads(file.read_bytes())=={}
print("PASS hook setup, path quoting, real CLI overlap and removal")
PY
