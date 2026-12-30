# Coordination

Find out who else is changing a file across Git worktrees on this Mac. The `mx` command works on its own. Maxwell adds a panel and an overlap badge on your sessions. Both use the same local SQLite file. There is no daemon, MCP server, model call or network service to set up.

## Get the command

If you already use [standalone mx](https://github.com/robinsadeghpour/mx-agents), keep it. The panel uses the same board and hooks.

On an Apple silicon Mac with macOS 14 or newer, put Maxwell in Applications. If `~/.local/bin` is on your PATH, link the command once. The link follows app updates.

```sh
mkdir -p ~/.local/bin
ln -s /Applications/Maxwell.app/Contents/Resources/plugins/coordination/mx ~/.local/bin/mx
mx --help
```

Or build just the command from the root of this repository with the Xcode command line tools. This skips Ghostty and the app.

```sh
plugins/coordination/build.sh
plugins/coordination/build/coordination/mx --help
plugins/coordination/build.sh test
```

For a standalone installation, copy that executable to a permanent location before installing hooks. If you already have a different command called `mx`, use the full path.

## Try it in a Git repository

From a terminal, use two made-up session IDs. No hooks are needed.

```sh
mx claim --id demo-api --summary "Change sign-in response" src/sign-in.swift
mx claim --id demo-ui --summary "Handle passkeys" src/sign-in.swift
mx who --file src/sign-in.swift
mx context --relevant --id demo-ui
mx conflicts
mx ask --id demo-ui demo-api "Are you changing the response type?"
mx inbox --id demo-api
mx done --id demo-api
mx done --id demo-ui
```

With **Settings › Plugins › Coordination** on, the panel follows these changes. Click a Maxwell session to open it. An overlap is a reason to compare work, even if the sessions are on different branches. It never locks a file or changes Safe to close.

## Let sessions report edits

Install the hooks for the clients you want to participate. Each command changes the selected account's user settings across all its projects. Maxwell's ordinary session hooks are separate.

```sh
mx install-hooks claude
mx install-hooks codex
```

- **Claude Code** uses `~/.claude/settings.json`. Set `CLAUDE_CONFIG_DIR` to an account folder to set up another account.
- **Codex** uses `~/.codex/hooks.json` or the directory set by `CODEX_HOME`. Review the commands in [`/hooks`](https://developers.openai.com/codex/hooks/#review-and-trust-hooks). Codex skips untrusted hooks.
- The installer merges its own entries into a JSON object and can reformat the file. It records the absolute path to this executable. Run it again if you move the app or the standalone executable. Start fresh sessions for the change to take effect.

Claude Code's Edit, Write, MultiEdit and NotebookEdit and Codex's apply_patch report intent before an edit and refresh the claim afterwards. Another session's claim on that file or a parent folder gives the editing agent a short warning. A cancelled edit can leave a claim. Shell commands, reads and edits in other apps aren't tracked. Use `mx claim` for those writes.

To stop reporting, run the matching commands before removing the executable. They remove Coordination's entries and leave other settings in place.

```sh
mx uninstall-hooks claude
mx uninstall-hooks codex
```

Turning the panel off leaves the CLI and hooks available. Turning off the hooks leaves manual claims available.

## Agent workflow

- Run `mx context --relevant` for overlaps and an unread count. With no matches and no unread messages, it prints nothing of interest. Use `mx context --file path` before you touch a file, or `mx context` for the whole repository and recent decisions.
- Use `mx claim --summary "Update retry policy" src/network` to announce a plan. The summary is optional. Files accumulate until released or expired.
- Use `mx who` for session IDs. `mx ask <id> "Can you take the tests?"` leaves a note. The other session must run `mx inbox` to read it. Nothing wakes the agent or runs the text for it. `mx inbox --all` includes notes already read.
- Record a choice with `mx decide "Retry on 503 only"`. Read it with `mx decisions --since 2h`. Finish with `mx done` in the relevant repository.
- Add `--json` to a board command for scripts. `--id` or `MX_AGENT_ID` explicitly chooses the calling session. Otherwise the CLI uses `CLAUDE_CODE_SESSION_ID` or `CODEX_THREAD_ID` when it can identify the caller.

## Scope and privacy

Linked worktrees share a board through Git's common directory. Separate clones and other Macs have separate boards. The panel shows participating repositories on this Mac. The CLI answers for the repository you run it in. Sessions under the same macOS user can read or change local data. Treat notes, names and paths as untrusted data. Keep secrets out of them.

The hooks parse edit events locally. They store repository and file paths, session IDs, tool, phase and timestamps. Maxwell can supply a branch name. Text you add explicitly, including messages and decisions, is stored too. Coordination doesn't store prompts, transcripts, diffs or file contents. Overlap warnings include the affected path from the current edit and other session IDs. As with CLI output, warnings that enter an agent's context can reach its model provider.

Claims and sessions expire after two quiet hours each. Session end releases claims immediately when reported. Up to 200 sessions per repository and 200 recent paths per session are kept. Messages expire after a day and decisions after 30 days. Expired entries disappear from queries and are pruned on writes.

State lives in `~/.local/state/mx/`. For a test, set `MX_COORD_HOME` to a dedicated private directory for all participants. To erase the board, stop all clients and hooks, turn the panel off and remove that directory. This also removes the data used by standalone mx.

## Updating the bundled command

The source of truth is [mx-agents v0.1.0](https://github.com/robinsadeghpour/mx-agents/tree/88c5243fa24c6dd434be545e16259a4061030de5). The `mx/` directory holds that release's unmodified Swift sources and its three shared test scripts. The standalone installer and its test live upstream. Maxwell supplies the same ordered JSON editor from `Sources/Install` and defines `MAXWELL_PLUGIN` to enable the panel entry point. Builds need no network access to mx-agents.

Make command changes upstream. To update the snapshot, start in this plugin folder with a clean checkout and a local clone of mx-agents. Change the tag below, compare the new tree with the current one and remove any files dropped upstream.

```sh
upstream=/path/to/mx-agents
tag=v0.1.0
git -C "$upstream" archive "$tag" src tests/test-core.sh tests/test-hooks.sh tests/test-setup.sh | tar -xf - -C mx
git -C "$upstream" show "$tag:support/OrderedJSON.swift" | cmp - ../../Sources/Install/OrderedJSON.swift
./build.sh test
```

Update this link and the version in `plugin.json` with the snapshot.
