// Docs pages, in sidebar order. Each page: one-sentence lede, then task-first sections.
// Headings are sentence case. Steps are numbered and name UI paths in bold.
import * as fig from "./figures.mjs";
import { k } from "./build-helpers.mjs";

const GH = "https://github.com/robinsadeghpour/maxwell";

export const sections = [
  { title: "Getting started", blurb: "Install Maxwell, connect it to Claude Code and open your first session.",
    pages: ["install", "first-session"] },
  { title: "Sessions", blurb: "How Maxwell sorts sessions, names them, and decides what's safe to close.",
    pages: ["groups", "safe-to-close", "cloud", "session-names", "projects", "search"] },
  { title: "Workspace", blurb: "Panels, the viewer, artifacts, accounts and themes.",
    pages: ["panels", "viewer", "accounts", "appearance", "voice"] },
  { title: "Plugins", blurb: "Coordination, Linear and Slack ship with Maxwell. Anyone can write another.",
    pages: ["coordination", "linear", "slack", "write-a-plugin"] },
  { title: "Reference", blurb: "Every key, every config line, and what Maxwell touches on your Mac.",
    pages: ["keyboard-shortcuts", "configuration", "command-line", "privacy"] },
];

export const pages = {
  install: {
    title: "Install and update",
    lede: "Maxwell runs on a Mac with Apple silicon and macOS 14 or later. You also need Claude Code.",
    body: `
<h2>Install</h2>
<ol class="steps">
<li>Install with <a href="https://brew.sh">Homebrew</a>:<pre><code>brew install --cask robinsadeghpour/maxwell/maxwell</code></pre>Or <a href="${GH}/releases/latest/download/Maxwell.dmg">download Maxwell</a>, open the DMG and drag Maxwell to Applications. Older versions are on <a href="${GH}/releases">Releases</a>. Maxwell is signed and notarized by Apple, so it opens without a warning.</li>
<li>Open Maxwell. With no session open, <strong>Set up Maxwell</strong> lists what's left: Claude Code, the session hooks, a claude.ai sign-in for artifacts, and notifications. Each step has one button; a finished step leaves the list and fills the progress bar. The list goes away once everything is done.</li>
</ol>
<p>The session hooks are how Maxwell learns what your sessions are doing. You can also install them with <strong>Maxwell › Install Hooks</strong> (${k("⇧ ⌘ H")}).</p>
<p class="note">Install Hooks backs up each account's <code>settings.json</code> before it adds anything. <code>Maxwell uninstall-hooks</code> restores them exactly. See <a href="/docs/privacy">What Maxwell touches</a>.</p>
<h2>Updates</h2>
<p>Maxwell checks GitHub for a new release every few hours. When one is ready, the bottom bar shows <strong>Restart to update</strong>. Nothing changes until you click it. Then Maxwell quits, swaps in the new version and opens again. If you opened Maxwell straight from the DMG, the update goes to Applications, and Maxwell opens from there from then on.</p>
<p>Your Claude sessions keep running the whole time, because they are background sessions. <strong>Maxwell › Check for Updates…</strong> checks right away. Every release is listed in the <a href="/changelog">changelog</a>.</p>
<h2>Homebrew</h2>
<p>A Maxwell installed with Homebrew updates itself the same way. Its cask is marked <code>auto_updates</code>, so <code>brew upgrade</code> leaves it alone. To update through Homebrew instead, run <code>brew upgrade --greedy maxwell</code>. Every release reaches Homebrew on its own.</p>
<p>If you installed <a href="/docs/coordination">Coordination hooks</a> using the bundled command, remove those separately with <code>mx uninstall-hooks claude</code> or <code>mx uninstall-hooks codex</code> before removing the app.</p>
<p>Before <code>brew uninstall --cask maxwell</code>, choose <strong>Maxwell › Uninstall Hooks</strong>. <code>brew uninstall --zap</code> also deletes your config, state and caches.</p>`,
  },

  "first-session": {
    title: "Start and bring in sessions",
    lede: "Sessions you start in Maxwell are Claude Code background sessions. They keep running when Maxwell closes or crashes.",
    figure: fig.bringIn("A terminal session moves into Maxwell and keeps its conversation."),
    body: `
<h2>Start a session</h2>
<p>${k("⌘ T")} starts a session in the folder of the project on screen, on the account with the most room. ${k("⌘ N")} asks for the folder and the account first.</p>
<p>Maxwell runs <code>claude --bg</code>, attaches the session in the middle pane, and selects it. Closing Maxwell detaches the terminal. The session goes on.</p>
<p>Claude Code only works in folders you've said it may. The first time you start a session in a new folder, Maxwell asks <strong>Let Claude work in this folder?</strong>, the same question Claude asks in a terminal. Click <strong>Trust Folder</strong> and the session starts.</p>
<h2>Resume a conversation from another folder</h2>
<p>Type <code>/resume</code> in any session and pick a conversation. When it belongs to another folder, Claude Code can't switch to it and only prints a command to run. Maxwell runs it for you: the conversation resumes in its own folder as a background session and opens in the pane. If the session you typed <code>/resume</code> in has no reply yet, Maxwell closes it.</p>
<h2>Bring in a terminal session</h2>
<p>Run <code>claude</code> in a terminal you opened in Maxwell and its row becomes the session, with the terminal live in the pane. Sessions running in another terminal app show up too, read-only. To move one into Maxwell, select it and click <strong>Bring into Maxwell</strong>. To move every one with a live process, choose <strong>Session › Bring Terminal Sessions into Maxwell…</strong>.</p>
<p>Maxwell ends the terminal's <code>claude</code>, waits for it to exit, and resumes the same conversation with <code>claude --bg --resume</code>, under the same id, account, folder and permission mode. The terminal tab is left at a shell prompt. A session in the middle of a turn moves when the turn ends.</p>
<p>If several Claude sessions run in the same folder and Maxwell can't tell which is the one you picked, it leaves them running and says so. Quit that one in its terminal (${k("⌃ C")} twice), then bring it in.</p>
<h2>Permission prompts</h2>
<p>Sessions Maxwell starts or brings in run with <code>--dangerously-skip-permissions</code> by default, so they don't stop before every command. To keep Claude's own permission mode, turn off <strong>Settings › General › Sessions › Skip permission prompts</strong>, or add this line to the config:</p>
<pre><code>skip-permissions = off</code></pre>`,
  },

  groups: {
    title: "Session groups",
    lede: "Every session is in exactly one group, picked by what it needs from you. You only have to look at the first two.",
    figure: fig.groups(),
    body: `
<h2>The six groups</h2>
<table><thead><tr><th>Group</th><th>Meaning</th></tr></thead><tbody>
<tr><td>Needs you</td><td>A permission prompt or question is open, or the turn ended on something only you can give: its status line says Needs you, or Claude Code marks it blocked. You get a notification.</td></tr>
<tr><td>Your turn</td><td>The turn is over and nothing runs. Read it, reply or close it.</td></tr>
<tr><td>Working</td><td>A turn or subagent is running, or the reply is in and background work it started is still running. Leave it alone.</td></tr>
<tr><td>Limited</td><td>It hit a usage limit. Resume when the window resets, or continue it on the account with the most room, with its whole conversation.</td></tr>
<tr><td>Safe to close</td><td>Every check passed. Expand the row to see each one.</td></tr>
<tr><td>Idle</td><td>Stopped and quiet for a day, or a question nobody answered for 3 days. Folded away.</td></tr>
</tbody></table>
<h2>Where the group comes from</h2>
<p>Maxwell asks Claude Code first. Each running session writes what it is doing: a turn running, a dialog waiting for you, or only background shells left. For background sessions, Claude Code also records how the last turn ended and, when it is blocked, what it needs from you. Maxwell then reads the session's status line, and only then the wording of the reply. A turn that ended on something only you can give is in Needs you, even while a shell it started keeps running.</p>
<p>Hooks make a change show at once. Claude Code rewrites its own files on every change, and Maxwell reads them again when they change, so a missed hook can't leave a session stuck in Working or Needs you. When a turn ends while a subagent or background shell is still running, the session stays in Working until Claude Code says it is idle. Hover the line under a session's title to see where its group came from. <code>Maxwell state</code> prints that for every session, and <code>Maxwell watch</code> prints every change as it happens.</p>
<p>A notification goes out once a session has stayed in Needs you or Your turn for a moment, and a session that asks the same question again doesn't notify twice. If Maxwell can't read Claude Code's files for a session, for example after a Claude Code update, the bottom bar says <strong>! unverified</strong> and the session's group rests on weaker evidence until it can.</p>
<p><strong>All projects</strong> (${k("⌘ 0")}) shows every session in these groups, so its count matches the bottom bar. A project shows only its own.</p>
<h2>Clear out old sessions</h2>
<p>Sessions keep running until something stops them, so a new Maxwell often finds some from days ago. They wait in Idle. Its <strong>stop all</strong> button stops the background ones with <code>claude stop</code>. Each keeps its conversation, and <strong>Undo</strong> or <strong>Recently closed</strong> brings it back. A session marked <em>in a terminal</em> belongs to that terminal, so end it there.</p>
<h2>Agents a session runs</h2>
<p>A session can hand work to subagents and background shells. Its row says so, like <em>work · 3 agents</em>, and the header shows a <strong>3 agents</strong> button. Hover it to see what each agent is doing. Click it, or press ${k("⇧ ⌘ G")}, to open Claude's own agent list in the terminal. There ${k("↑")} ${k("↓")} pick an agent and ${k("⏎")} opens its chat, where you can read along and message it. ${k("Esc")} goes back to the main conversation.</p>
<h2>Move through sessions</h2>
<p>${k("J")} and ${k("K")} move up and down the list, and ${k("⏎")} opens a session. ${k("⌘ J")} jumps to the next session that needs you, across every project.</p>
<p>${k("⇧ ⌘ I")} shows or hides Idle. How long a stopped session waits before it folds into Idle is set by <code>idle-after</code>, 24 hours by default.</p>
<h2>Right-click a session</h2>
<p>The row menu opens, renames, moves the session to another project, pins it, marks it, brings it in from a terminal, or closes it.</p>
<p><strong>Pin to Top</strong> lists the session first, under Pinned, and Close all leaves it alone until you unpin it. <strong>Mark As</strong> puts a session under Your turn, Safe to close or Idle when you disagree with Maxwell. The mark holds until the session's next turn, then Maxwell decides again. A working session can't be marked.</p>`,
  },

  "safe-to-close": {
    title: "Safe to close",
    lede: "Closing a session that's still working, or waiting on you, costs you work. So Maxwell only calls a session safe when it can prove it.",
    figure: fig.safe("Each check says what it found and where the answer came from."),
    body: `
<h2>The rules</h2>
<ol class="steps">
<li><strong>Unknown is never safe.</strong> If Maxwell can't check something, the session isn't safe.</li>
<li><strong>It needs proof of a finished task.</strong> Nothing is running, including background tasks and subagents. Its last message ends in <strong>Safe to close</strong>, or asks nothing and offers nothing. Everything it changed is committed and pushed, and the PR is merged if there is one. In a checkout many sessions share, files left uncommitted since before the session began don&rsquo;t count against it.</li>
<li><strong>A final read by a small model, when the session didn&rsquo;t say.</strong> A reply that ends in <strong>Safe to close</strong> is taken at its word once every other check passes. Otherwise, only for sessions that passed everything else, Haiku reads the last message once and has to answer <code>finished</code>. Each read costs about $0.0002.</li>
<li><strong>You see the evidence.</strong> Each safe session lists every check and where its result came from.</li>
<li><strong>Checked again at the moment of closing.</strong> If anything changed, that session is skipped.</li>
<li><strong>Closing never deletes.</strong> Maxwell only runs <code>claude stop</code>, which keeps the conversation.</li>
<li><strong>"Not safe" teaches it.</strong> Mark a wrong call and it becomes a test case, so the mistake can't repeat. The session stays under Your turn until its next turn.</li>
<li><strong>You have the last word.</strong> Right-click › Mark As › Safe to close puts a session there although a check fails. Its banner says which checks still fail, and closing it doesn't stop on them.</li>
</ol>
<h2>The status line</h2>
<p>Every session is asked to end each reply with one line: <strong>Safe to close</strong>, <strong>Not done</strong> or <strong>Needs you</strong>, and a few words. Maxwell shows it on the row. <strong>Needs you</strong> moves the session to Needs you, and <strong>Not done</strong> keeps it out of Safe to close. A <strong>Safe to close</strong> line is one more piece of evidence, never enough alone. A session that started before Maxwell asked gets the request with your next prompt. <code>wrap-line = off</code> turns it off.</p>
<h2>Close sessions</h2>
<p>${k("⇧ ⌘ X")} closes every safe session in the project you're in (every project under All projects), except pinned ones. It shows the list and asks first. ${k("⇧ ⌘ ⌫")} closes the selected session: at once when it's safe, otherwise after saying what's still open.</p>
<p>${k("⌘ Z")} undoes a close for 10 seconds. Anything closed in the last 7 days can be reopened from <strong>Recently closed</strong>.</p>
<p>Finished sessions can close by themselves: <strong>Settings › General › Close finished sessions after</strong>, or <code>auto-close = 10m</code>. Maxwell then closes a session once it has ended its reply with <strong>Safe to close</strong>, passes every check and has been quiet that long. That includes a session that handed its work to another one. The session you have open, pinned ones and ones you reopened stay. It is off until you turn it on.</p>
<h2>Plugin checks</h2>
<p>Plugins can add checks, and the same rules apply. A plugin that isn't running can't vouch, so its checks turn unknown. A check from before the session's last activity doesn't count. The Linear plugin can add "Linear ticket done". The Slack plugin adds "Replied on Slack" to sessions started from a message.</p>
<h2>Tune it</h2>
<pre><code>judge = on        <span class="c"># off skips the model read, so nothing is ever safe</span></code></pre>
<p>Run <code>Maxwell state</code> in a terminal to audit every session and see which check holds each one back.</p>`,
  },

  cloud: {
    title: "Cloud sessions",
    lede: "Claude Code can run a session on Anthropic's cloud machines instead of your Mac. Maxwell starts them, lists them with your other sessions, and moves work there and back.",
    body: `
<p>A cloud session runs on a fresh Linux machine that clones your repository from GitHub at your branch's last push. It keeps going when your Mac sleeps, and it uses the same plan usage as a session on your Mac. Nothing of it runs on your Mac, so it takes no memory here.</p>
<h2>What to send there</h2>
<p>Work that can finish without you, and that tests or CI can check: a fix with a clear plan, a failing test, a dependency bump, a PR waiting on CI. Keep work on your Mac when it needs your eyes or your machine: UI you judge by looking at it, the iOS Simulator, local services and secrets, or a Mac app such as Maxwell itself. Cloud machines run Linux.</p>
<h2>Start one</h2>
<ol class="steps">
<li>Press ${k("⌥ ⌘ N")}, or ${k("⌘ N")} and then <strong>Cloud</strong> (${k("⌥ ⌘ ↑")}).</li>
<li>Pick the project and the account, and write the task. A cloud session needs one to start.</li>
<li>Press ${k("⏎")}. Maxwell runs <code>claude --cloud "&lt;task&gt;"</code> in the project's folder and opens the session.</li>
</ol>
<p class="note">Push your branch first. Commits that aren't pushed and uncommitted changes don't go along; with Cloud picked, the panel says so under the project before you start. A folder Claude Code hasn't been allowed to work in yet asks first, as it does for a session on your Mac.</p>
<h2>Send a session there</h2>
<p>When a session on your Mac has a plan and the rest is work it can do alone, choose <strong>Session › Send to Cloud…</strong> (${k("⌥ ⌘ ↑")}). Maxwell asks the session to commit, push its branch and write a short brief: the goal, what's done, what's left and how to check it. A cloud session starts from that brief and the pushed branch, and the session on your Mac stops. <strong>Recently closed</strong> brings it back.</p>
<p>If the branch isn't pushed, the session asks you something instead of writing the brief, or no brief comes within 10 minutes, nothing moves and the session stays on your Mac.</p>
<h2>In the list</h2>
<p>Cloud sessions sit in the same groups as the others, with <strong>cloud</strong> in their second line and the project their repository belongs to. Maxwell reads their state from Claude Code every 20 seconds. A question shows in <strong>Needs you</strong> and sends a notification. A finished turn shows in <strong>Your turn</strong> with Claude's own one-line summary.</p>
<p>Open one and its claude.ai page shows in the middle pane, signed in to that account, so you can read and reply there. Sign in once per account; Maxwell asks the first time. From the line under the title:</p>
<ul>
<li><strong>Open in browser</strong> (${k("⇧ ⌘ O")}): the same page in the account's browser.</li>
<li><strong>Bring to Mac</strong> (${k("⌥ ⌘ ↓")}): a new terminal runs <code>claude --teleport</code> in a fresh worktree of the project, so your checkout stays as it is. The conversation continues on your Mac.</li>
<li><strong>Archive…</strong> (${k("⇧ ⌘ ⌫")}): asks, then archives the session. Claude stops in the cloud; the conversation stays readable on claude.ai.</li>
</ul>
<p>A cloud session is never <strong>Safe to close</strong>: Maxwell can't look inside the cloud machine's checkout, and unknown is never safe. Archive it when you're done with it.</p>
<h2>What it needs</h2>
<ul>
<li>A claude.ai login in Claude Code on that account (Pro, Max, Team or Enterprise), and GitHub connected for the repository. Run <code>/web-setup</code> once in Claude Code if <code>claude --cloud</code> asks for it.</li>
<li>Secrets your tests need, set up in the cloud environment on claude.ai/code. Your Mac's <code>.env</code> files don't go along.</li>
<li>Your personal <code>~/.claude/CLAUDE.md</code>, skills and plugins stay on your Mac. A cloud session reads what the repository commits: its <code>CLAUDE.md</code>, <code>.claude/settings.json</code> and skills.</li>
</ul>`,
  },

  "session-names": {
    title: "Session names",
    lede: "A session keeps Claude's title when that title says something. Otherwise Maxwell names the task once, so every row reads at a glance.",
    body: `
<h2>Where a name comes from</h2>
<p>Claude Code titles some sessions with only a slug (<code>acme-75</code>), something generic ("Continue Previous Task") or the first words of the prompt ("hi, do I need to do"). For those, Haiku reads the start of the session and names the task. It happens once per session and costs about $0.0003.</p>
<h2>Rename a session</h2>
<p>Right-click the row and choose <strong>Rename</strong>. Your name always wins. Maxwell never renames a session you named.</p>
<p>A name you give with <code>/rename</code> in Claude Code shows in Maxwell within seconds, and Haiku never replaces it. A name set with Rename in Maxwell comes first.</p>
<h2>Name every session yourself</h2>
<p>If you name your sessions yourself, turn off <strong>Settings › General › Sessions › Name sessions automatically</strong>, or add this line to the config:</p>
<pre><code>auto-titles = off</code></pre>
<p>Each session then shows what Claude Code shows: the name you gave it with <code>/rename</code>, or its own title. Haiku never titles it, and Bring into Maxwell keeps its name.</p>
<h2>See every title</h2>
<p><code>Maxwell titles</code> lists every session's title and where it came from: Claude, Haiku or you.</p>`,
  },

  projects: {
    title: "Projects and the rail",
    lede: "Each session belongs to a project, its git repo by default. A rail on the left, like the macOS Dock, switches between them.",
    figure: fig.rail("Pinned projects stay on the rail. Others appear when something there needs you."),
    body: `
<h2>Switch projects</h2>
<p>Rest the pointer at the left edge and the rail slides in. Click a project, or press ${k("⌘ 1")} to ${k("⌘ 9")}. ${k("⌘ 0")} shows every project. ${k("⌃ ⌘ P")} keeps the rail shown.</p>
<p>Pin the projects you work on, in <strong>Settings › Projects</strong> or with <code>project-pin</code> lines. Unpinned projects only appear on the rail while one of their sessions needs you.</p>
<h2>Logos</h2>
<p>Each project shows its own logo, redrawn in Maxwell's style. Maxwell looks in the project's folders for an app icon, an <code>apple-touch-icon</code>, an <code>icon</code>, a <code>logo</code> or a favicon, shallower first. With none, it draws a two-letter monogram. <strong>Settings › Projects › Choose…</strong> picks one by hand.</p>
<pre><code>project-logo-style = engraved   <span class="c"># engraved | pixel | monogram</span>
project-logo = Acme ~/projects/acme/apps/web/app/icon.png</code></pre>
<h2>Group folders into a project</h2>
<p>Worktrees count as their repo. To group other folders, add a <code>project</code> line with a path glob:</p>
<pre><code>project = Orbit ~/projects/orbit*</code></pre>
<h2>Move a session</h2>
<p>Right-click a session and choose <strong>Move to Project</strong>, or drag the row onto a project on the rail. When a session's transcript points at another project, its row suggests the move.</p>`,
  },

  search: {
    title: "Search and actions",
    lede: "One box finds any session, project or action. Press ⌘P, or Shift twice.",
    figure: fig.search(),
    body: `
<h2>Find a session</h2>
<p>${k("⌘ P")} or ${k("⇧ ⇧")} opens search. It matches a session's title, project, branch, account, last message and every file it touched. ${k("↑")} ${k("↓")} move, ${k("⏎")} opens, ${k("Esc")} or a click outside closes.</p>
<h2>Run an action</h2>
<p>${k("⌘ K")} shows actions only: every menu command, plus the actions plugins add. Each shows its shortcut, and every shortcut can be changed in <strong>Settings › Keys</strong>.</p>`,
  },

  voice: {
    title: "Voice mode",
    lede: "Maxwell says which session needs you. You answer out loud, and your words are typed into it.",
    body: `
<h2>Turn it on</h2>
<p>Voice mode is off until you turn it on in <strong>Settings › Voice</strong>. Then ${k("⌃ ⌥ M")} starts and ends it from any app. While it is on, an orb sits at the bottom of the screen; its × ends it too.</p>
<h2>Answer a session</h2>
<p>When a session needs you, Maxwell says its name and what it asks, then listens for 25 seconds. Say your answer. Once you pause, your words are typed into that session exactly as you said them, and it carries on. Nothing rewrites your reply on the way.</p>
<p>If the 25 seconds pass, ${k("⌃ ⌥ A")} or a click on the orb opens the microphone again. A second session that starts waiting meanwhile is only named; its question comes when the first is answered.</p>
<p>A reply that is only one of these is a command, in English or German: <strong>skip</strong> leaves the session for later, <strong>repeat</strong> says the question again, <strong>goodbye</strong> ends voice mode. <strong>Cancel</strong> as your last word takes back what you just said.</p>
<p>Permission prompts are said but not answered by voice. Sessions in another terminal app and cloud sessions are not announced, because Maxwell can't type into them.</p>
<h2>What hears you, what speaks</h2>
<p>Hearing happens on your Mac, with the speech model in macOS 26 or later. What you say is never sent anywhere. Pick the one language Maxwell listens for in Settings › Voice.</p>
<p>Speaking uses your Mac's own voice. With an <a href="https://elevenlabs.io">ElevenLabs</a> API key, pasted in Settings › Voice and kept in the Keychain, it uses an ElevenLabs voice instead; then the lines Maxwell says, which hold session names and their questions, are sent to ElevenLabs. If ElevenLabs refuses a line, your Mac's voice says it and Settings › Voice shows why.</p>
<p>The microphone is open only while Maxwell waits for an answer.</p>`,
  },

  panels: {
    title: "Panels and layout",
    lede: "Sessions, usage, system and plugins are panels that sit left, right or bottom. The viewer stays on the right, beside its session.",
    figure: fig.panels(),
    body: `
<h2>Move a panel</h2>
<p>Drag a panel's header to another side, or pick a side from its ${k("⋯")} menu, which also hides it. A side with two or more panels shows a stripe of their names; click one to show or hide it. Panels remember their place on each screen, like tool windows in JetBrains IDEs. The viewer always sits on the right, with its tabs in the title bar.</p>
<h2>Fill the window</h2>
<p>${k("⇧ ⌘ ↩")} fills the window with what you're in: the session, the viewer or a plugin panel such as Linear. Double-click a session's tab to fill the window with the session, or a document's tab for the viewer. A plugin panel also fills from its ${k("⋯")} menu or a double-click on its header. ${k("⇧ ⌘ ↩")} again brings the split back, and so does clicking another session's tab. ${k("Esc")} also ends a fill of the viewer or a plugin panel; in the terminal, Esc belongs to Claude. While one half fills the window, the other keeps its tab on show in the title bar: click it to go back. The status bar says ${k("⇧ ⌘ ↩")} back to split.</p>
<p>A key that goes to something the fill hides, like ${k("⌥ ⌘ 2")} for the terminal while the viewer fills the window, brings the split back first.</p>
<h2>Toggle sides</h2>
<table><thead><tr><th>Key</th><th>Action</th></tr></thead><tbody>
<tr><td>${k("⌘ B")}</td><td>Left panels</td></tr>
<tr><td>${k("⌥ ⌘ B")}</td><td>Right panels</td></tr>
<tr><td>${k("⌥ ⌘ J")}</td><td>Bottom panels</td></tr>
<tr><td>${k("⌥ ⌘ 6")}</td><td>Plugins</td></tr>
</tbody></table>
<p>Prefer ${k("⌘ J")} for the bottom panel, VS Code style? Rebind it:</p>
<pre><code>keybind = cmd+j=toggle-bottom
keybind = cmd+shift+j=next-needs-you</code></pre>
<h2>Session tabs</h2>
<p>The title bar has a tab for each session or terminal you opened, and it stays until you close it. A tab stays where it opened: a new one goes right after the tab on show, and going back to one never moves it. Close the tab on show and the one you visited before it comes back. When the row runs out of room, tabs that don't fit wait in ${k("⌄")} after the last one; it turns orange when one of them needs you.</p>
<h2>The middle pane</h2>
<p>The middle is always the attached Claude session, in a Ghostty terminal. ${k("⌘ −")} and ${k("⌘ =")} change the terminal's text size without touching the rest of the window.</p>`,
  },

  viewer: {
    title: "Files and artifacts",
    lede: "Files and claude.ai artifacts a session writes open on the right, beside the session that made them.",
    figure: fig.artifact("An artifact opens signed in to the account its session runs on."),
    body: `
<h2>Markdown files</h2>
<p>When a session writes or mentions a Markdown file, it opens in the viewer, rendered. Click any file path in a session's terminal to open it there too: the pointer turns into a hand and the path is underlined when Maxwell can find the file. Relative paths are looked up from the session's folder. In a terminal you opened yourself, ${k("⌘")}-click a path.</p>
<h2>Tabs</h2>
<p>The viewer keeps each session's files and artifacts in tabs, the way VS Code and Cursor do. They sit in the title bar, right of the line where the viewer begins, followed by reload for an artifact, the folder and ${k("⋯")}. When they don't all fit, the others get narrower first, then wait in ${k("⌄")}. In a narrow window the folder and reload buttons move into ${k("⋯")}, the tabs may use empty title bar to the left, and only then is a long name shortened in the middle. A file the session opens goes into the preview tab, shown in italics, and its next file replaces it. Press ${k("⌥ ⌘ P")}, double-click the tab, or choose Keep Open from its menu or ${k("⋯")} to keep it. While you're reading a tab you kept, the session's next file waits in a preview tab behind it.</p>
<p>A path you click gets a tab of its own. Files you click in the folder tree open in the preview tab. Click × or middle-click to close a tab, or press ${k("⌘ W")} while you're in the viewer. Drag tabs to reorder them. Right-click a tab for Close Others, Close All, Reveal in Finder and Copy Path.</p>
<p>Each tab keeps your place: go back to it and it's scrolled where you left it. A tab that gets something new while you're on another one shows a purple dot. When the tabs don't fit, ${k("⌄")} at the end of the strip lists them all, and turns purple when a tab out of sight has something new. ${k("⌥ ⌘ ←")} and ${k("⌥ ⌘ →")} step through the tabs. Tabs come back when Maxwell restarts.</p>
<h2>The folder</h2>
<p>${k("⇧ ⌘ T")} shows the session's folder beside the page, and stays until you hide it. Drag its edge to size it; double-click the edge for the default width. Click a file to preview it, double-click it or press ${k("↩")} to give it a tab of its own, and click a folder to open or close it. Files a session writes appear as they land, files git ignores are dimmed, and the file on show is selected.</p>
<h2>Full size</h2>
<p>Double-click a tab, or press ${k("⇧ ⌘ ↩")} while you're in the viewer, and it fills the window: a wide artifact, a long plan, without leaving Maxwell. The tab you double-clicked is kept, so the session's next file can't replace it. The same again, ${k("Esc")}, or a click on the session's tab brings it back. The session keeps running behind it, at its own size. The session itself can fill the window the same way, from its tab or with ${k("⇧ ⌘ ↩")} in the terminal.</p>
<p>TSV and CSV files show as a table.</p>
<h2>Artifacts</h2>
<p>When a session publishes a claude.ai artifact, it opens in the viewer signed in as that session's account. Publishing it again reloads its tab in place. Click an artifact link in the terminal to open it the same way.</p>
<table><thead><tr><th>Key</th><th>Action</th></tr></thead><tbody>
<tr><td>${k("⌥ ⌘ R")}</td><td>Reload the artifact</td></tr>
<tr><td>${k("⇧ ⌘ ↩")}</td><td>Fill the window with it, or come back</td></tr>
<tr><td>${k("⇧ ⌘ O")}</td><td>Open it in the account's browser</td></tr>
<tr><td>${k("⌥ ⌘ P")}</td><td>Keep the tab open</td></tr>
<tr><td>${k("⌥ ⌘ ←")} ${k("⌥ ⌘ →")}</td><td>Previous or next tab</td></tr>
<tr><td>${k("⌘ W")}</td><td>Close the tab (in the viewer)</td></tr>
</tbody></table>
<h2>Sign in once per account</h2>
<ol class="steps">
<li>Open <strong>Settings › Accounts</strong> (${k("⌘ ,")} then ${k("⌘ 3")}). Each account has a claude.ai row with the email it uses in Claude Code.</li>
<li>Click <strong>Sign in…</strong>. claude.ai's own page opens. Sign in with that email, using Google or email.</li>
<li>The window closes by itself and the row says <strong>Signed in</strong>. Repeat for your other accounts.</li>
</ol>
<p class="note">Sign in with Apple doesn't load inside Maxwell. If Google refuses the page, use "Continue with email". If the email has a sign-in link, copy it and click <strong>Paste link</strong> above the page.</p>
<p>Or skip Settings: the first artifact from an account shows <strong>Sign in to claude.ai</strong> right in the viewer. Logins stay separate and survive restarts. <strong>Sign out</strong> removes one.</p>
<h2>Open artifacts in a browser instead</h2>
<pre><code>artifacts = browser
browser = work firefox container Work   <span class="c"># &lt;account&gt; &lt;browser&gt; [profile|container &lt;name&gt;]</span></code></pre>
<p>Browsers: <code>default</code>, <code>zen</code>, <code>firefox</code>, <code>chrome</code>, <code>brave</code>, <code>edge</code>, <code>vivaldi</code>, <code>arc</code>, <code>safari</code>. Firefox-family profiles go by name, Chromium profiles by folder (<code>Default</code>, <code>Profile 1</code>).</p>`,
  },

  accounts: {
    title: "Accounts and usage",
    lede: "Maxwell reads every Claude Code account on your Mac and shows how much room each one has left.",
    figure: fig.usage(),
    body: `
<h2>Add an account</h2>
<p>Each account is a Claude Code config folder. Add one in <strong>Settings › Accounts</strong>, or with a line per account:</p>
<pre><code>account = work ~/.claude
account = personal ~/.claude-personal</code></pre>
<p>Run <strong>Maxwell › Install Hooks</strong> again after adding one, so its sessions report in.</p>
<h2>Usage</h2>
<p>The Usage panel shows 5-hour and weekly use for every account, with reset times. The System panel shows CPU and memory for Claude Code, Maxwell and the whole Mac. Click it, or choose Panels › System Details, for the last five minutes of CPU and what each session uses with the commands it runs; click a session there to open it.</p>
<p>New sessions from ${k("⌘ T")} go to the account with the most room. A session that hits its limit moves to <strong>Limited</strong>. Resume it when the window resets, or press ${k("⇧ ⌘ M")} to continue it on the account with the most room. It stays the same session, with its whole conversation: Maxwell stops it on its account, resumes it on the other one and sends "continue". To pick the account, press ▾ beside the banner's button, or right-click the row and choose <strong>Continue on</strong>. The Limited header's button moves every limited session in the list at once.</p>
<p>With <code>auto-continue = on</code> in the config, Maxwell does this by itself. A background session that stops at its limit continues on the account with the most room, and the account it left rests until its reset. When every account is at its limit, the session waits and gets "continue" when its limit lifts, or moves as soon as another account has room. <code>auto-continue-skip</code> keeps an account out of it, both ways. Each move is a line in <code>~/.local/state/maxwell/continue.log</code>.</p>
<p>As a last rung, <code>api-account</code> and <code>api-daily-cap</code> let limited work continue on an account that bills the Anthropic API, only when every other account is at its limit and only up to that many dollars a day. At the cap Maxwell stops those turns; they go back to a subscription account as soon as one has room.</p>`,
  },

  appearance: {
    title: "Themes and appearance",
    lede: "Themes come in a light and dark pair and follow macOS. Graphite, Silver and Paper ship with Maxwell.",
    body: `
<h2>Switch light and dark</h2>
<p>${k("⇧ ⌘ L")} switches between the pair, or use <strong>View › Appearance</strong>: Light, Dark, Follow System.</p>
<pre><code>appearance = system      <span class="c"># system | light | dark</span>
theme-light = paper      <span class="c"># paper | silver-light | your own</span>
theme-dark = graphite    <span class="c"># graphite | silver | your own</span></code></pre>
<h2>Glass</h2>
<p><strong>Settings › Appearance</strong> has sliders for the glass tint and blur. They preview live. Panes with text never go below 72% tint, so text stays readable at either extreme.</p>
<pre><code>background-opacity = 0.74   <span class="c"># 0.3 … 1</span>
background-blur = 20        <span class="c"># 0 (clear) … 64</span>
motion = on                 <span class="c"># off: no slides or fades</span></code></pre>
<h2>Your own theme</h2>
<p>Themes are small token files. Copy one from <a href="${GH}/tree/main/Resources/themes">Resources/themes</a> into <code>~/.config/maxwell/themes/</code>, change it, and name it in <code>theme-light</code> or <code>theme-dark</code>.</p>
<h2>App icon</h2>
<p><strong>Settings › Appearance</strong> shows every app icon as a picture. <code>auto</code> follows the appearance.</p>`,
  },

  coordination: {
    title: "Coordination",
    lede: "See when Claude Code and Codex are changing the same file, even on different branches in linked Git worktrees.",
    body: `
<h2>See who is working where</h2>
<p>Turn on <strong>Settings › Plugins › Coordination</strong>. The panel lists overlaps first. Click a Maxwell session to open it. An overlap adds a badge to the session. It never locks the file or changes Safe to close.</p>
<h2>Get the command</h2>
<p>Already using <a href="https://github.com/robinsadeghpour/mx-agents">standalone mx</a>? Keep it. The panel reads the same board. Otherwise, with Maxwell in Applications and <code>~/.local/bin</code> on your PATH, link the bundled command once. It works with Maxwell closed.</p>
<pre><code>mkdir -p ~/.local/bin
ln -s /Applications/Maxwell.app/Contents/Resources/plugins/coordination/mx ~/.local/bin/mx</code></pre>
<h2>Report edits automatically</h2>
<p>Run the line for each client you want. Each command changes that account's user settings across all its projects. These hooks are separate from Maxwell's session hooks.</p>
<pre><code>mx install-hooks claude
mx install-hooks codex</code></pre>
<p>In Codex, review the new commands in <code>/hooks</code>. Start fresh sessions. When one session is about to edit a file another has claimed, it gets a short warning. Claude Code's edit tools and Codex's <code>apply_patch</code> report files. For shell commands, use <code>mx claim</code>.</p>
<h2>Ask from a session</h2>
<pre><code>mx who --file src/sign-in.swift
mx claim --summary "Handle passkeys" src/sign-in.swift
mx context --relevant
mx conflicts
mx decisions --since 2h
mx done</code></pre>
<p>Outside an agent session, add <code>--id demo</code> to identify yourself. Use <code>mx ask &lt;id&gt; "Are you changing the response type?"</code> to leave a note. The other session sees it when it runs <code>mx inbox</code>. Notes never start a turn.</p>
<h2>Privacy and removal</h2>
<p>The local board in <code>~/.local/state/mx/</code> keeps paths, session IDs, activity times, branch names and the text you add. The hooks discard prompts, file contents and patches. Warnings include paths and session IDs in the editing agent's context and can reach its model provider. Claims expire after two quiet hours, messages after a day and decisions after 30 days.</p>
<p>Turn off the panel in Settings. Remove the hooks separately with <code>mx uninstall-hooks claude</code> and <code>mx uninstall-hooks codex</code>. The <a href="${GH}/tree/main/plugins/coordination">command guide</a> covers multiple accounts, a standalone build and a two-session example.</p>`,
  },

  linear: {
    title: "Linear",
    lede: "The Linear plugin shows which ticket each session works on, and keeps its status current.",
    figure: fig.linear("Suggested moves come first. One click each."),
    body: `
<h2>Connect</h2>
<ol class="steps">
<li>In Maxwell, turn on <strong>Settings › Plugins › Linear</strong>. The plugins that come with Maxwell start off.</li>
<li>In Linear, open <strong>Settings › Security &amp; access</strong> and create a personal API key.</li>
<li>In Maxwell, paste it in <strong>Settings › Plugins › Linear › API key</strong>. It's stored in the Keychain, and only this plugin can read it.</li>
</ol>
<p>Without a key the plugin still shows ticket ids from branch names, and adds no check.</p>
<h2>How a session links to a ticket</h2>
<p>First by branch: <code>robin/acme-56-billing-totals</code> is ACME-56. Linear's own branch format works, or any branch segment that starts with one of your team keys. When the branch says nothing, the plugin reads the transcript and links the ticket the session clearly worked on.</p>
<h2>What it shows</h2>
<ul>
<li><strong>Row badge</strong>, like <code>ACME-56 · In Progress</code>. Green when done, amber when a move is suggested. Click opens the ticket, and so does <strong>Open Ticket in Linear</strong> in ${k("⌘ K")}.</li>
<li><strong>Safe to close</strong> can wait for the ticket: with <code>linear.wait-for-ticket = on</code> it gets "Linear ticket done", which passes when the ticket is Done, Canceled or Duplicate. Off by default, because a ticket often outlives the session.</li>
<li><strong>Linear panel</strong>: suggested moves first, then your tickets by status. Each line says how its sessions stand.</li>
</ul>
<h2>Status moves</h2>
<table><thead><tr><th>When</th><th>It suggests</th></tr></thead><tbody>
<tr><td>A session works on a ticket in Backlog or Todo</td><td>Move to In Progress</td></tr>
<tr><td>The session's PR is open</td><td>Comment with the PR link</td></tr>
<tr><td>The PR merged and the ticket isn't done</td><td>Move to Done</td></tr>
</tbody></table>
<pre><code>linear.sync = suggest    <span class="c"># suggest | auto | off</span>
linear.writes = live     <span class="c"># dry-run logs moves instead of sending them</span></code></pre>`,
  },

  slack: {
    title: "Slack",
    lede: "The Slack plugin lists who is waiting on a reply from you. It reads only, and never posts, reacts or drafts.",
    figure: fig.plugins(),
    body: `
<h2>Connect</h2>
<ol class="steps">
<li>In Maxwell, turn on <strong>Settings › Plugins › Slack</strong>. The plugins that come with Maxwell start off.</li>
<li>Press ${k("⌘ K")} and choose <strong>Connect Slack…</strong>. Slack's "create app" page opens with the manifest filled in: a user token with read-only scopes, no bot, no events.</li>
<li>Click <strong>Create</strong>, then <strong>Install to Workspace</strong>. If your workspace needs an admin to approve apps, they approve it there.</li>
<li>Copy the <strong>User OAuth Token</strong> (<code>xoxp-…</code>) from OAuth &amp; Permissions into <strong>Settings › Plugins › Slack</strong>. Maxwell keeps it in the Keychain.</li>
</ol>
<h2>The list</h2>
<ul>
<li><strong>Answer first</strong>: bugs, customers, and anyone who asked again.</li>
<li><strong>Questions and requests</strong>: everything else that waits on you, oldest first.</li>
<li><strong>You said you'd do it</strong>: you replied "on it" or reacted 👀. It comes back on top if they ask again.</li>
</ul>
<p>Click a row to open the message in Slack. <strong>Handled</strong> hides it until they write again. ${k("⇧ ⌘ S")} opens the next message waiting on you.</p>
<h2>Start a session from a message</h2>
<p><strong>Start Session</strong> starts a Claude session with the message, its thread and the link, and links the two. The session row shows <strong>Slack · Mara</strong>, and its Safe to close list gets <strong>Replied on Slack</strong>, which fails until you've answered in that thread. When the session finishes, the row moves to the top as <strong>Session done, reply</strong>.</p>
<p class="note">The plugin's Slack client allows five read methods and throws on anything else before a request is made. Handled and snooze marks live on your Mac, never in Slack.</p>`,
  },

  "write-a-plugin": {
    title: "Write a plugin",
    lede: "A plugin is a folder with a manifest and a program, in any language. It talks to Maxwell with JSON lines over stdin and stdout.",
    body: `
<h2>What a plugin can add</h2>
<table><thead><tr><th>Where</th><th>What</th></tr></thead><tbody>
<tr><td>Session row</td><td>Badges, like <code>ACME-56 · In Progress</code>, with tooltip fields</td></tr>
<tr><td>Safe to close</td><td>Checks, shown with the built-in ones</td></tr>
<tr><td>Menus, ⌘K, keys</td><td>Actions, global or per session</td></tr>
<tr><td>Panels</td><td>Lists and empty states, drawn natively</td></tr>
<tr><td>Notifications</td><td>A macOS notification</td></tr>
<tr><td>Settings</td><td>Fields and secrets</td></tr>
</tbody></table>
<p>There's no HTML and no custom drawing. A panel is data, sections of rows, and Maxwell draws it with the same components as the rest of the window, in every theme.</p>
<h2>The folder</h2>
<pre><code>~/.config/maxwell/plugins/hello/
  plugin.json    <span class="c"># the manifest: id, settings, actions, panels</span>
  hello          <span class="c"># the program: a binary, or a script with a #! line</span></code></pre>
<p>Installing is copying the folder in. Maxwell picks it up without a restart. A user plugin with the same id replaces a bundled one.</p>
<h2>The wire</h2>
<p>Newline-delimited JSON-RPC 2.0. Maxwell sends <code>initialize</code>, then <code>sessions/changed</code> with every session. The plugin answers with <code>session/annotate</code>, <code>panel/set</code> and <code>notify</code>.</p>
<pre><code>→ {"jsonrpc":"2.0","id":1,"method":"initialize","params":{…}}
← {"jsonrpc":"2.0","id":1,"result":{}}
→ {"jsonrpc":"2.0","method":"sessions/changed","params":{…}}
← {"jsonrpc":"2.0","method":"session/annotate","params":{…}}</code></pre>
<h2>When it fails</h2>
<p>A plugin that exits, hangs or floods is shown as stopped, its checks turn unknown, and Maxwell restarts it after 1, 5 and 30 seconds. After three failures in five minutes it stays stopped, with <strong>Restart</strong> and <strong>Open Log</strong> in Settings › Plugins.</p>
<h2>Start from the example</h2>
<p><a href="${GH}/tree/main/examples/plugins">examples/plugins/hello</a> is a complete plugin in Python. It badges every session with its branch and adds a panel and an action. The full protocol is in <a href="${GH}/blob/main/docs/plugins.md">docs/plugins.md</a>.</p>`,
  },

  "keyboard-shortcuts": {
    title: "Keyboard shortcuts",
    lede: "Every action has a key, and every key can be changed in Settings › Keys or with a keybind line.",
    body: `
<h2>Sessions</h2>
<table><thead><tr><th>Key</th><th>Action</th></tr></thead><tbody>
<tr><td>${k("⌘ P")} or ${k("⇧ ⇧")}</td><td>Search sessions, projects and actions</td></tr>
<tr><td>${k("⌘ K")}</td><td>Actions only</td></tr>
<tr><td>${k("J")} ${k("K")}, ${k("⏎")}</td><td>Move through sessions, open one</td></tr>
<tr><td>${k("⌘ J")}</td><td>Next session that needs you</td></tr>
<tr><td>${k("⌘ T")}</td><td>New session in the open session's folder or project, on the account with the most room</td></tr>
<tr><td>${k("⌥ ⌘ T")}</td><td>A new terminal at the top of the sidebar, in the current session's folder</td></tr>
<tr><td>${k("⌘ N")}</td><td>New session: pick the project (search all your repos) and account. From a terminal: <code>open -a Maxwell .</code></td></tr>
<tr><td>${k("⌥ ⌘ N")}</td><td>New <a href="/docs/cloud">cloud session</a></td></tr>
<tr><td>${k("⌥ ⌘ ↑")}</td><td>Send the session to the cloud (asks first)</td></tr>
<tr><td>${k("⌥ ⌘ ↓")}</td><td>Bring a cloud session to this Mac</td></tr>
<tr><td>${k("⇧ ⌘ ⌫")}</td><td>Close the session: at once when it's safe, otherwise after saying what's still open</td></tr>
<tr><td>${k("⌘ ⌫")}</td><td>The same, in the session list, for the session or terminal under the cursor. In the terminal it deletes the line you're typing</td></tr>
<tr><td>${k("⇧ ⌘ X")}</td><td>Close all safe (asks first)</td></tr>
<tr><td>${k("⌘ Z")}</td><td>Undo the last close</td></tr>
<tr><td>${k("⇧ ⌘ I")}</td><td>Show or hide Idle</td></tr>
<tr><td>${k("⇧ ⌘ G")}</td><td>Open the session's agent list</td></tr>
<tr><td>${k("⇧ ⌘ M")}</td><td>Continue a limited session on the account with the most room, with its whole conversation</td></tr>
</tbody></table>
<h2>Projects</h2>
<table><thead><tr><th>Key</th><th>Action</th></tr></thead><tbody>
<tr><td>${k("⌘ 0")}</td><td>All projects</td></tr>
<tr><td>${k("⌘ 1")} – ${k("⌘ 9")}</td><td>One project</td></tr>
<tr><td>${k("⌃ ⌘ P")}</td><td>Keep the projects rail shown</td></tr>
</tbody></table>
<h2>Terminal</h2>
<table><thead><tr><th>Key</th><th>Action</th></tr></thead><tbody>
<tr><td>${k("⌘ ⌫")}</td><td>Delete to the start of the line</td></tr>
<tr><td>${k("⌥ ⌫")}</td><td>Delete a word</td></tr>
<tr><td>${k("⌘ V")}</td><td>Paste text, copied files as paths, or a screenshot as an image</td></tr>
<tr><td>${k("⌘ −")} ${k("⌘ =")}</td><td>Terminal text size</td></tr>
</tbody></table>
<h2>Panels and viewer</h2>
<table><thead><tr><th>Key</th><th>Action</th></tr></thead><tbody>
<tr><td>${k("⌘ B")}, ${k("⌥ ⌘ B")}, ${k("⌥ ⌘ J")}</td><td>Toggle left, right, bottom panels</td></tr>
<tr><td>${k("⌥ ⌘ 6")} – ${k("⌥ ⌘ 9")}</td><td>Plugin panels, in their order on the stripe (every one is in the Panels menu and ⌘K)</td></tr>
<tr><td>${k("⇧ ⌘ ↩")}</td><td>What you're in fills the window: the session, the viewer or a plugin panel; again to come back (also a double-click on a session's or document's tab). Esc also ends a fill of the viewer or a plugin panel</td></tr>
<tr><td>${k("⇧ ⌘ T")}</td><td>Show or hide the session's folder beside the viewer's page</td></tr>
<tr><td>${k("⌥ ⌘ P")}</td><td>Keep the viewer tab open</td></tr>
<tr><td>${k("⌥ ⌘ ←")} ${k("⌥ ⌘ →")}</td><td>Previous or next viewer tab</td></tr>
<tr><td>${k("⌘ W")}</td><td>Close the viewer tab, when the viewer has focus</td></tr>
<tr><td>${k("⌥ ⌘ R")}</td><td>Reload the artifact</td></tr>
<tr><td>${k("⇧ ⌘ O")}</td><td>Open the artifact in the account's browser</td></tr>
<tr><td>${k("Esc")}</td><td>Close search, the palette or a panel</td></tr>
</tbody></table>
<h2>App</h2>
<table><thead><tr><th>Key</th><th>Action</th></tr></thead><tbody>
<tr><td>${k("⇧ ⌘ L")}</td><td>Switch light and dark</td></tr>
<tr><td>${k("⌘ ,")}</td><td>Settings (${k("⌘ 1")} – ${k("⌘ 7")} for each section)</td></tr>
</tbody></table>
<h2>Change a key</h2>
<p>In <strong>Settings › Keys</strong>, click a shortcut and press the new keys. ${k("⌫")} clears it, ${k("Esc")} cancels. It writes a line to the config. <code>none</code> removes a default.</p>
<pre><code>keybind = cmd+shift+n=new-session</code></pre>`,
  },

  configuration: {
    title: "Configuration",
    lede: "One plain text file, one key = value per line. Maxwell reloads it the moment you save, and the Settings window writes the same file.",
    body: `
<h2>Where it lives</h2>
<pre><code>~/.config/maxwell/config</code></pre>
<h2>Common keys</h2>
<pre><code>appearance = system           <span class="c"># system | light | dark</span>
theme-light = paper
theme-dark = graphite
font-size = 13                <span class="c"># lists, panels and the viewer</span>
terminal-font-size = 12       <span class="c"># ⌘− and ⌘= change this one</span>
account = work ~/.claude      <span class="c"># &lt;name&gt; &lt;CLAUDE_CONFIG_DIR&gt;, one line per account</span>
project-pin = Acme            <span class="c"># projects kept on the rail, in order</span>
rail = auto                   <span class="c"># auto slides in at the left edge, shown keeps it visible</span>
idle-after = 24h              <span class="c"># quiet time before a stopped session folds into Idle</span>
judge = on                    <span class="c"># off skips the model read, so nothing is ever safe</span>
skip-permissions = on         <span class="c"># off keeps Claude's own permission mode</span>
auto-titles = on              <span class="c"># off: sessions keep the names you give them</span>
confirm-close = on            <span class="c"># off: an unfinished session closes without asking</span>
auto-close = off              <span class="c"># 10m, 1h: finished sessions close by themselves after that much quiet</span>
voice = off                   <span class="c"># on: voice mode, ⌃⌥M from any app</span>
voice-name = Ada              <span class="c"># what voice mode calls you</span>
voice-language = en-US        <span class="c"># the language it hears: en-US, en-GB, de-DE</span>
wrap-line = on                <span class="c"># off: replies don't end with a status line</span>
notify = true                 <span class="c"># a notification when a session needs you</span>
notify-sound = Funk           <span class="c"># none, or a macOS sound: Glass, Ping, Submarine…</span>
notify-done = false           <span class="c"># true: also one when a session finishes its turn</span>
auto-open = true              <span class="c"># open .md files and artifacts a session writes</span>
artifacts = viewer            <span class="c"># viewer | browser</span></code></pre>
<h2>Plugin settings</h2>
<p>Each plugin's settings are lines named after it. Secrets such as API keys go in the Keychain, never here.</p>
<pre><code>linear.enabled = true
linear.sync = suggest</code></pre>
<p>The full list of keys, with defaults, is in <a href="${GH}/blob/main/docs/config.md">docs/config.md</a>.</p>`,
  },

  "command-line": {
    title: "Command line",
    lede: "The Maxwell binary answers a few commands in a terminal, for auditing and undoing.",
    body: `
<p>Run them with the binary inside the app:</p>
<pre><code>/Applications/Maxwell.app/Contents/MacOS/Maxwell state</code></pre>
<table><thead><tr><th>Command</th><th>What it does</th></tr></thead><tbody>
<tr><td><code>state</code></td><td>Every session by group, and for each stopped one, every Safe to close check with its result and source</td></tr>
<tr><td><code>titles</code></td><td>Every session's title and where it came from</td></tr>
<tr><td><code>accounts</code></td><td>The accounts Maxwell knows and their config folders</td></tr>
<tr><td><code>install-hooks</code></td><td>The same as Maxwell › Install Hooks</td></tr>
<tr><td><code>uninstall-hooks</code></td><td>Restores each account's settings from the backup</td></tr>
</tbody></table>`,
  },

  privacy: {
    title: "What Maxwell touches",
    lede: "Everything stays on your Mac. Maxwell sends nothing anywhere, apart from the Haiku reads and the cloud session listing, which go through your own Claude account, crash reports you can turn off, and what plugins you turn on.",
    figure: fig.pipeline("Hooks write one log. One pure reducer turns it into the state of every session."),
    body: `
<h2>Files and settings</h2>
<table><thead><tr><th>What</th><th>Where</th><th>Undo</th></tr></thead><tbody>
<tr><td>Hook entries for 6 events</td><td>each account's <code>settings.json</code>, backed up first</td><td><code>uninstall-hooks</code></td></tr>
<tr><td>One line that samples usage</td><td>your status-line script, backed up first</td><td>same</td></tr>
<tr><td>A status line that shows nothing and samples usage, only where an account has none</td><td>that account's <code>settings.json</code></td><td>same</td></tr>
<tr><td>The hook program</td><td><code>~/.local/share/maxwell/</code></td><td>delete the folder</td></tr>
<tr><td>Event log</td><td><code>~/.local/state/maxwell/events.jsonl</code></td><td>delete the folder</td></tr>
<tr><td>Config</td><td><code>~/.config/maxwell/config</code></td><td>delete the file</td></tr>
<tr><td>claude.ai logins</td><td>Maxwell's own WebKit storage, one per account</td><td>Settings › Accounts › Sign out</td></tr>
<tr><td>Optional Coordination hooks</td><td>Claude Code's <code>settings.json</code> or Codex's <code>hooks.json</code></td><td><code>mx uninstall-hooks claude</code> or <code>mx uninstall-hooks codex</code></td></tr>
<tr><td>Coordination board</td><td><code>~/.local/state/mx/</code></td><td>turn off the panel and hooks, then delete the folder</td></tr>
<tr><td>Plugins</td><td><code>~/.config/maxwell/plugins/</code></td><td>delete the folder</td></tr>
<tr><td>Plugin secrets</td><td>Keychain, "Maxwell plugin &lt;id&gt;"</td><td>Settings › Plugins › Remove</td></tr>
<tr><td>ElevenLabs key, if you add one</td><td>Keychain, "Maxwell voice dev.maxwell.app"</td><td>Settings › Voice › Remove</td></tr>
</tbody></table>
<h2>How it works</h2>
<p>Hooks append each session event to one log file, from every account, whether Maxwell is open or not. The hook is a small C program that takes about 2 ms and always exits 0, so it can never block Claude Code.</p>
<p>One pure reducer turns that log into the state of every session. The app folds it at launch and follows it live. Nothing else changes session state.</p>
<h2>What leaves your Mac</h2>
<ul>
<li><strong>Haiku reads</strong>, through your own Claude account: the final Safe to close check for replies without a status line, and names for sessions without a readable title.</li>
<li><strong>Cloud sessions</strong>: every 20 seconds Maxwell asks Claude Code's Sessions API for each account's cloud sessions, signed in with that account's own Claude Code login, which it reads from the Keychain item Claude Code keeps it in. The login is never stored, logged or sent anywhere else.</li>
<li><strong>Coordination</strong> stores its board locally. Overlap warnings include paths and peer session IDs. Warnings and command output in an agent’s context can reach its model provider.</li>
<li><strong>Linear</strong>, once you add a key: reads tickets and makes the moves you accept.</li>
<li><strong>Slack</strong>, once you add a token: reads your DMs, mentions and threads.</li>
<li><strong>Voice mode</strong>, once you add an ElevenLabs key: the lines Maxwell says, which hold session names and their questions, go to ElevenLabs to be spoken. What you say is turned into text on your Mac and goes nowhere.</li>
<li><strong>Crash reports</strong>, unless you turn them off: see below.</li>
</ul>
<h2 id="crash-reports">Crash reports</h2>
<p>When the released Maxwell crashes, or its window stops responding for 3 seconds, it sends a report to <a href="https://sentry.io">Sentry</a>, so a crash gets fixed without anyone having to write in. A crash is sent the next time Maxwell opens. Development builds never send one.</p>
<p>A report holds the kind of crash, the stack of each thread (Maxwell's own functions and the system libraries they called), Maxwell's version, the macOS version, the Mac model, chip and memory, and a random ID for this Mac, so one Mac crashing ten times counts once.</p>
<p>It holds nothing from your work. Before a report leaves your Mac, Maxwell removes every path, file name, quoted text, email address and your macOS user name from it, keeps only the file name of each program, and drops the breadcrumbs, the locale, time zone, disk sizes and the Mac's name. Your sessions, prompts, transcripts, projects and accounts are never part of it. The code that does this is <a href="${GH}/blob/v1/Sources/Model/CrashScrub.swift">CrashScrub.swift</a>.</p>
<p>To turn crash reports off, untick <strong>Send crash reports</strong> in Settings › General, or add <code>crash-reports = off</code> to your config.</p>`,
  },
};
