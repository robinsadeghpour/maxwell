<p align="center">
  <img src="docs/readme/flow.gif" width="800" alt="Session events flow in from the left, pass through Maxwell, and leave sorted into four lines: needs you, your turn, working, safe to close">
</p>

<h1 align="center">Maxwell</h1>

<p align="center">
  <b>The session manager for Claude Code.</b><br>
  See every Claude Code session across your projects and accounts: which ones need you, which are still working, and which you can close.
</p>

<p align="center">
  <img alt="macOS" src="https://img.shields.io/badge/macOS-native-111?style=flat-square&logo=apple&logoColor=white">
  <img alt="For Claude Code" src="https://img.shields.io/badge/for-Claude%20Code-d97757?style=flat-square">
  <img alt="Built on Ghostty" src="https://img.shields.io/badge/terminal-libghostty-555?style=flat-square">
  <img alt="MIT licence" src="https://img.shields.io/badge/licence-MIT-2f8a4c?style=flat-square">
</p>

<p align="center">
  <a href="#install">Install</a> ·
  <a href="#what-you-see">What you see</a> ·
  <a href="#safe-to-close-means-safe">Safe to close</a> ·
  <a href="#keys">Keys</a> ·
  <a href="#configure">Configure</a>
</p>

<p align="center">
  <img src="docs/readme/tour.gif" width="880" alt="Animated tour of the Maxwell window: a session asks for permission and jumps to Needs you, search finds a session by a file it touched, a finished session passes six checks and closes, a session hits its usage limit and moves to another account, and a plan opens rendered beside the session">
</p>

---

## Why

Running ten or twenty Claude Code sessions across projects and accounts turns your head into the scheduler. Which session was working on which feature? Who is waiting for an answer? Which account still has usage left? Can I close this one, or is it still doing something?

Maxwell keeps track so you don't have to. It reads what every session is doing, groups them by what they need from you, and only calls a session safe to close when it can prove it.

The name comes from Maxwell's demon, the thought-experiment creature that sits at a gate and sorts what passes through.

<p align="center">
  <img src="docs/readme/hero.svg" width="880" alt="Session names drift in, pass through the pixel demon, and come out sorted into Needs you, Your turn, Working and Safe to close">
</p>

## What you see

| Group | Meaning |
|---|---|
| **Needs you** | A permission prompt or question is open, or the turn ended on something only you can give: its status line says Needs you, or Claude Code marks it blocked. You get a notification. |
| **Your turn** | The turn is over and nothing runs. Read it, reply or close it. |
| **Working** | A turn or subagent is running, or the reply is in and background work it started is still running. Leave it alone. |
| **Limited** | It hit a usage limit. Resume when the window resets, or continue it on the account with the most room, with its whole conversation. |
| **Safe to close** | Every check passed. Expand the row to see each one. |
| **Idle** | Stopped and quiet for a day. Folded away. |

Maxwell takes each group from Claude Code's own record first: what the process says it is doing (`sessions/<pid>.json`), and for background sessions its verdict on the last turn (`jobs/<id>/state.json`). Then it reads the session's status line, and only then the wording of the reply. Hooks make the change show at once, and the next listing confirms or corrects it within seconds. Hover the line under a session's title to see where its group came from. `Maxwell state` prints the same thing for every session.

- **Projects stay separate.** A rail on the left, like the macOS Dock, switches between projects. Pinned projects always stay; the others appear while a session there is open. Each project shows its own logo, redrawn in Maxwell's style.
- **The real session, in place.** The middle pane is the actual Claude session, attached in a Ghostty terminal. Closing Maxwell doesn't stop it.
- **Files open beside the session, in tabs.** When a session writes or mentions a Markdown file, it opens on the right, rendered, in a preview tab that its next file replaces, like VS Code's. Its tabs sit in the title bar over the viewer, right of the session tabs. Click any file path in the session to give it a tab of its own; ⌥⌘P keeps a preview tab, and a double-click on a tab keeps it and fills the window with the viewer. Each tab keeps your place, a dot marks a tab with something new, ⌥⌘← → step through them, and they come back after a restart.
- **Artifacts too, in the right account.** When a session publishes a claude.ai artifact, it opens on the right, signed in to that session's account; a republish reloads it in place. Each account signs in once, on claude.ai's own page, and keeps its own login. Click an artifact link in the terminal to open it the same way, or ⇧⌘O for the account's browser profile or container.
- **Cloud sessions too.** Sessions running on Anthropic's cloud machines sit in the same groups, marked cloud, with their claude.ai page in the pane. ⌥⌘N starts one, ⌥⌘↑ sends a session there (it commits, pushes and writes a brief first), ⌥⌘↓ brings one back into a fresh worktree. See [Cloud sessions](https://runmaxwell.com/docs/cloud).
- **Answer out loud.** In voice mode (⌃⌥M, off until you turn it on) Maxwell says which session needs you and what it asks; your spoken reply is typed into it word for word. Hearing happens on your Mac.
- **Usage for every account.** 5-hour and weekly use with reset times, next to CPU and memory for your Claude processes.
- **Panels go where you want them.** Sessions, viewer, usage and system can sit left, right or bottom, collapse to a stripe, and remember their place on each screen, like tool windows in JetBrains IDEs.
- **Names you can read at a glance.** A session keeps Claude's title when it says something. When it's only a slug ("acme-75"), generic ("Continue Previous Task") or the first words of the prompt ("hi, do I need to do"), Haiku names the task once, for about $0.0003. Right-click a session to rename it yourself. Your name always wins. `Maxwell titles` lists every title and where it came from.
- **Right-click a session** to open, rename, move it to another project, bring it in from a terminal, or close it.
- **Coordination.** See when Claude Code and Codex are changing the same file, even across Git worktrees. Turn on [Coordination](plugins/coordination/README.md) in Settings › Plugins. The [`mx` command](https://github.com/robinsadeghpour/mx-agents) also works on its own. Run `mx who --file src/sign-in.swift` to see who's there, or install the optional edit hooks to warn the agent before an overlap. Nothing is locked.
- **Plugins.** Linear and Slack also ship with Maxwell. Linear shows each session's ticket and status on its row and adds "ticket done" to Safe to close. Slack lists who is waiting on a reply from you; Start Session links a session to the message, and it isn't safe to close until you've replied. Anyone can write a plugin in any language ([`docs/plugins.md`](docs/plugins.md)).
- **Search everything.** ⌘P, or Shift twice, finds a session by title, project, branch, account, last message or a file it touched.

## Safe to close means safe

Closing a session that's still working, or that's waiting on you, costs you work. So Maxwell is strict:

1. **Unknown is never safe.** If Maxwell can't check something, the session isn't safe.
2. **It needs proof of a finished task.** Nothing is running, including background tasks and subagents. Its last message ends in **Safe to close**, or asks nothing and offers nothing. Everything it changed is committed and pushed, and the PR is merged if there is one. In a checkout many sessions share, files left uncommitted since before the session began don't count against it.
3. **The session says where it stands.** Every session is told to end each reply with one status line: **Safe to close**, **Not done** or **Needs you**, and a few words. Maxwell shows it on the session, and "Not done" or "Needs you" keeps it from being safe. `wrap-line = off` stops asking for it.
4. **A final read by a small model, when the session didn't say.** A reply that ends in **Safe to close** is taken at its word once every other check passes. Otherwise, only for sessions that passed everything else, Haiku reads the last message once and has to answer `finished`. Each read costs about $0.0002.
5. **You see the evidence.** Each safe session lists every check and where its result came from. "Close all safe" covers the open project, leaves pinned sessions alone, and shows the list first.
6. **Checked again at the moment of closing.** If anything changed, that session is skipped.
7. **Closing never deletes.** Maxwell only runs `claude stop`, which keeps the conversation. Undo for 10 seconds, and reopen anything from Recently closed for 7 days. You can close any session yourself too, from its right-click menu or ⇧⌘⌫. If it isn't safe yet, Maxwell says what's still open and asks first.
8. **It can close them for you.** With `auto-close = 10m`, a session that says **Safe to close** and passes every check closes by itself after ten quiet minutes. The open one, pinned ones and ones you reopened stay. Off by default.
9. **"Not safe" teaches it.** Mark a wrong call and it becomes a test case, so the mistake can't repeat.

Run `Maxwell state` to audit every session and see which check holds each one back.

## Keys

| Key | Action |
|---|---|
| ⌘P or ⇧⇧ | Search sessions, projects and actions |
| ⌘K | Actions only |
| J / K, ⏎ | Move through sessions, open one |
| ⌘J | Next session that needs you |
| ⌘0 / ⌘1–9 | All projects / one project |
| ⌘T | New session in the open session's folder or project, on the account with the most room |
| ⌥⌘T | New terminal: a plain shell at the top of the sidebar, in the current session's folder (or right-click a session › Open Terminal Here). Run `claude` in it and the row becomes that session. Double-click its row to rename it. Terminals come back after a restart, in the same folders, with their names and what they showed (the last 5,000 lines, kept in `~/.local/state/maxwell/terminals`, readable only by you). Closing one asks first if a command is still running, and offers Undo |
| ⌘N | New session: pick the project (search all your repos) and account. From a terminal: `open -a Maxwell .` |
| Esc or click outside | Close search, the palette or a panel |
| ⇧⌘⌫ | Close the session: at once when it's safe, otherwise after saying what's still open |
| ⌘⌫ | The same, in the session list, for the row under the cursor. In the terminal it deletes the line you're typing |
| ⇧⌘X | Close all safe (asks first) |
| ⌘⌫, ⌥⌫ | In the terminal: delete to the start of the line, delete a word |
| ⌘V | Paste text, copied files (as paths) or a screenshot (as an image) |
| ⌘Z | Undo the last close |
| ⌘B, ⌥⌘B, ⌥⌘J | Toggle left, right, bottom panels |
| ⇧⌘↩ | What you're in fills the window: the session, the viewer or a plugin panel (or double-click a session's or document's tab); again to come back (Esc too, for the viewer or a plugin panel). Artifacts get big without leaving Maxwell |
| ⇧⌘T | Show or hide the session's folder beside the viewer's page; drag its edge to size it |
| ⌥⌘P | Keep the current file or artifact open (a double-click on its tab does too) |
| ⌥⌘R, ⇧⌘O | Reload the artifact, open it in the account's browser |
| ⇧⌘I | Show or hide Idle |
| ⇧⌘L | Switch light and dark (View › Appearance: Light, Dark, Follow System) |
| ⌘K › Open Ticket in Linear | Open the session's Linear ticket (⇧⌘O belongs to Open in Browser) |
| ⌘, | Settings: General, Appearance, Accounts, Projects, Plugins, Keys, Advanced (⌘1–7 inside) |

Every key can be changed with a `keybind` line in the config.

## Install

You need a Mac with Apple silicon, macOS 14 or later, and Claude Code.

1. Install with [Homebrew](https://brew.sh):

   ```sh
   brew install --cask robinsadeghpour/maxwell/maxwell
   ```

   Or [download Maxwell](https://github.com/robinsadeghpour/maxwell/releases/latest/download/Maxwell.dmg), open it and drag Maxwell to Applications. Older versions are on [Releases](https://github.com/robinsadeghpour/maxwell/releases). Maxwell is signed and notarized by Apple, so it opens without a warning.
2. Open Maxwell. **Set up Maxwell** lists what's left: Claude Code, the session hooks (how Maxwell learns what your sessions are doing), a claude.ai sign-in for artifacts, and notifications. Each step has one button, and a finished step leaves the list.

### Updates

Maxwell checks GitHub for a new release every few hours. When one is ready, the bottom bar shows **v0.1.7 ready · Restart to update**. Nothing changes until you click it. Then Maxwell quits, swaps in the new version and opens again. Your Claude sessions keep running the whole time, because they are background sessions. **Maxwell › Check for Updates…** checks right away.

Installed with Homebrew? Maxwell still updates itself. The cask is marked `auto_updates`, so `brew upgrade` leaves it alone, and `brew upgrade --greedy maxwell` updates it through Homebrew if you prefer. Before `brew uninstall`, choose **Maxwell › Uninstall Hooks**.

### Signing in to claude.ai, once per account

Artifacts need a claude.ai login, and each account has its own. Maxwell already knows which account every session runs on, so it always picks the right login. You only sign in once per account.

1. Open **Settings › Accounts** (⌘, then ⌘3). Each account has a **claude.ai** row with the email it uses in Claude Code.
2. Click **Sign in…**. claude.ai's own sign-in page opens. Sign in with that email, using Google or email. Sign in with Apple doesn't work inside Maxwell.
3. The window closes by itself and the row says **Signed in**. Do the same for the other accounts.

Or skip Settings: the first artifact from an account shows **Sign in to claude.ai** in the viewer, and you sign in right there.

- The logins stay separate and survive restarts. **Sign out** removes one.
- If Google refuses the page, use "Continue with email". If the email has a sign-in link, copy it, then click **Paste link** above the page.
- Signed in with the wrong email? The artifact says "This account can't open the artifact". **Sign in again** clears that login so you can use the right one.
- **Open in browser** (⇧⌘O) uses the browser, profile or container set for that account in Settings › Accounts.

## What it touches on your Mac

Your sessions, prompts and transcripts stay on your Mac, apart from what this list names. There are no usage analytics. What Maxwell sends:

- **Haiku reads** (the last Safe to close check, and names for sessions without a readable title) and the **cloud session listing**, through your own Claude account.
- **Crash reports**, on by default, to Sentry. Maxwell removes paths, file names, quoted text, emails and your user name first; your sessions, prompts and projects are never in one. Turn them off in Settings › General. [What a report holds](https://www.runmaxwell.com/docs/privacy#crash-reports).
- **A check of GitHub** for a new release, every few hours.
- **The iPhone app, only after you pair one.** Sessions travel end-to-end encrypted through a relay. Notifications and the Live Activity pass through push services readable, and by default name no session. [Phone privacy](docs/phone-privacy.md).
- **Plugins and voice, only after you add a key.** Linear talks to Linear's API. Slack reads your DMs, mentions and threads, read only. Voice mode sends the lines Maxwell speaks, which include session names and their questions, to ElevenLabs.

The optional Coordination hooks put file paths and peer session IDs in overlap warnings. Warnings and command output that enter a session’s context can reach its model provider.

| What | Where | Undo |
|---|---|---|
| Hook entries for 6 events | each account's `settings.json`, backed up next to it first | `Maxwell uninstall-hooks` restores them exactly |
| One line that samples usage | your status-line script, backed up first | same |
| A status line that shows nothing and samples usage, only where an account has none | that account's `settings.json` | same |
| The hook program (C, ~2 ms, always exits 0) | `~/.local/share/maxwell/` | delete the folder |
| Event log, and the status-line rule the hook gives new sessions | `~/.local/state/maxwell/` | delete the folder |
| Config | `~/.config/maxwell/config` | delete the file |
| claude.ai logins, one per account | Maxwell's own WebKit storage | Settings › Accounts › Sign out |
| Optional Coordination hooks | Claude Code’s `settings.json` or Codex’s `hooks.json` | `mx uninstall-hooks claude` or `mx uninstall-hooks codex` |
| Local claims, decisions and messages | `~/.local/state/mx/` | turn off Coordination and its hooks, then delete the folder |
| Your plugins | `~/.config/maxwell/plugins/` | delete the folder |
| Plugin secrets (Linear API key, Slack token) | Keychain, "Maxwell plugin <id>" | Settings › Plugins › Remove |
| ElevenLabs key for voice mode, if you add one | Keychain, "Maxwell voice dev.maxwell.app" | Settings › Voice › Remove |

## Configure

`~/.config/maxwell/config` reloads the moment you save it. The Settings window writes the same file.

```
theme = graphite              # graphite | silver | paper | your own theme file
font-size = 13                # lists, panels and the viewer
terminal-font-size = 12       # ⌘− and ⌘= change this one
account = work ~/.claude      # <name> <CLAUDE_CONFIG_DIR>, one line per account
project-pin = Acme            # projects kept on the rail, in order
rail = auto                   # auto slides in at the left edge, shown keeps it visible
project-logo-style = engraved # engraved | pixel | monogram
idle-after = 24h              # quiet time before a stopped session folds into Idle
auto-close = off              # 10m: finished sessions close by themselves after that much quiet
judge = on                    # off skips the model read, so nothing is ever safe
wrap-line = on                # sessions end each reply with a status line Maxwell reads
notify = true
auto-open = true
artifacts = viewer            # viewer (beside the session, signed in) | browser
```

The full list of keys, with defaults, is in [`docs/config.md`](docs/config.md). Themes are small token files in `Resources/themes`. Put your own in `~/.config/maxwell/themes/`.

## How it works

```
Claude Code hooks ─┐
status line tap ───┼─▶ events.jsonl ─▶ reduce(State, Event) ─▶ the window
claude agents ─────┘
```

- **Hooks** append each session event to one log file, from every account, whether Maxwell is open or not.
- **One pure reducer** turns that log into the state of every session. The app folds it at launch and follows it live. Nothing else changes session state.
- **Sessions you start in Maxwell** are Claude Code background sessions (`claude --bg`), so they survive the app closing or crashing. Sessions running in another terminal are shown read-only.
- **The terminal** is [libghostty](https://ghostty.org), pinned to one commit and upgraded on purpose.

Speed and memory are checked on every build by `./measure.sh`: window on screen under 300 ms, under 150 MB idle and at launch peak, and 20 open sessions under 400 MB.

## Develop

[CONTRIBUTING.md](CONTRIBUTING.md) is the short version, [docs/engineering-standard.md](docs/engineering-standard.md) says how the code is organised, and [docs/cleanup-plan.md](docs/cleanup-plan.md) is the work in progress.

You need Xcode 27 with the Metal Toolchain (`xcodebuild -downloadComponent MetalToolchain`) and Zig 0.17 (`brew install zig`). Releases also need a Developer ID Application certificate, an App Store Connect API key in [asc](https://github.com/rorkai/App-Store-Connect-CLI) for notarization, and [uv](https://docs.astral.sh/uv/) for the DMG. The top of `release.sh` lists the one-time setup.

```sh
./build.sh          # builds Maxwell Dev (first run also builds Ghostty, ~3 min)
./build.sh test     # reducer and verdict tests, from recorded real hook payloads
./measure.sh        # performance budgets, fails loudly
```

### Releasing

Releases are built by GitHub Actions on a clean Mac, one at a time. Add the version to the website changelog (`site/src/changelog.mjs`, then `node site/src/build.mjs`), push `v1`, and start the **Release** workflow from the Actions tab or with:

```sh
gh workflow run release.yml -R robinsadeghpour/maxwell -f version=0.1.13 -f notes="What changed"
gh run watch -R robinsadeghpour/maxwell "$(gh run list -R robinsadeghpour/maxwell -w release.yml -L 1 --json databaseId -q '.[0].databaseId')"
```

It runs `release.sh` from `v1`: tests, builds, signs with the Developer ID certificate, has Apple notarize the app and the DMG, pushes `main` and publishes the DMG and zip. A version that's already released is refused, and a second release waits for the first. GhosttyKit is cached, so zig only runs when its pinned commit changes. `dry_run` only tests and builds. The [Homebrew tap](https://github.com/robinsadeghpour/homebrew-maxwell) follows releases on its own within 30 minutes (`packaging/homebrew/bump-cask.sh`). A release made on a Mac bumps it right away.

The certificate and the notary key are secrets of the repo's `release` environment, which only `v1` and `main` can use. `packaging/ci/set-release-secrets.sh` puts them there. `./release.sh 0.1.13 "What changed"` still releases from a Mac set up as the top of `release.sh` describes.

**Maxwell Dev** is a separate app with its own ID, name and a "dev" badge on its Dock icon. It works on your real sessions and config, but quitting, crashing or relaunching it never touches the Maxwell you work in. The released Maxwell changes only when you click **Restart to update**.

`MAXWELL_PLUGINS_DIR` points Maxwell at another plugins folder, `MAXWELL_LINEAR_FIXTURES` and `MAXWELL_SLACK_FIXTURES` make the plugins read recorded fixtures, and `MAXWELL_AGENTS_FIXTURE` replaces `claude agents --json` with a file, for screenshots of demo sessions.

Scripted test runs (anything with `--quit-after`) are quiet: no Dock icon, the window stays behind yours and never takes focus, and keys and clicks are injected inside the app with `--keys "2:shift shift;3:esc"` and `--click "4:700,600"`. Screenshots come from `--snap`.

| Folder | What's in it |
|---|---|
| `Sources/Model` | Data shape, event parsing, reducer, safe-to-close verdict, config. No AppKit. |
| `Sources/App` | App delegate, window, store, probes (agents, git, transcripts), CLI |
| `Sources/UI` | The component set, rail, panels, search, viewer, libghostty embed, themes, motion |
| `Sources/Install` | Hook installer that edits settings without reordering them |
| `Sources/Plugins` | Plugin host: discovery, the JSON-RPC wire, restarts, Keychain secrets |
| `Sources/Bridge` | The phone app's way in: relay connection, pairing, state, commands, pushes ([docs/phone.md](docs/phone.md)) |
| `Sources/Voice` | Voice mode: hearing you on this Mac, speaking, typing your reply into the session ([docs/voice.md](docs/voice.md)) |
| `Sources/ClaudeCode` | What Maxwell assumes about Claude Code: cloud sessions, `claude attach` on a windowless terminal, following a transcript |
| `plugins/` | Plugins that ship with Maxwell (Linear, Slack, Coordination) and the Swift plugin SDK |
| `examples/plugins/` | A complete plugin in 55 lines of Python |
| `hook/` | The hook and status-line tap, in C |
| `scripts/` | `check-standard.py`, the engineering standard's ratchet, and its baseline |
| `docs/` | Config reference and the images in this README |
| `site/` | The website, [runmaxwell.com](https://www.runmaxwell.com). Docs and changelog live in `site/src/`; `node site/src/build.mjs` writes the pages |

Ghostty is pinned to `8046a2360340ec9788e0089da5a9ed0378adf0ea`. To upgrade, change the commit in `build.sh`, rebuild and re-run both commands above.

## Status

Early. v1 covers the core: what needs you, projects, accounts, safe closing. Next, roughly in order:

- A supervisor that handles the obvious "go on" for you, and suggests improvements you accept or reject
- A phone app

## Licence

MIT. Ghostty is MIT, JetBrains Mono is OFL 1.1, marked is MIT, highlight.js is BSD-3-Clause.
