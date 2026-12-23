# CLAUDE.md

Urchin is a free macOS menu bar app that lists the dev servers running on this
Mac, by project, so you can open, copy or stop them. It does one thing: it shows
the servers your agents leave running, and stops them.
SwiftUI + AppKit, macOS 26+, distributed as a notarized DMG with Sparkle.

Alex is the designer and PM, and authors every commit. Claude is the tech lead
and owns the code end to end, up to the commit.

## Principles

1. **Simple beats clever.** The smallest readable solution that works. No
   abstraction with one implementation, no config for a value that never changes,
   no scaffolding for later.
2. **Native first.** `MenuBarExtra`, system menus, `Toggle`, the standard About
   panel, system fonts and colors. The rows are the only thing drawn by hand.
3. **Linear behavior.** One owner per piece of state, no state that can
   contradict another.
4. **The system is the truth.** Urchin keeps no list of its own: every row is what's
   listening right now. No database, no history.
5. **One thing perfectly.** A feature that dilutes the core gets cut, not
   half-built.
6. **Invisible interactions.** Nobody ever waits on an animation.

## Designing an interaction

- **Write the moment down first.** What is the user doing, what do they expect,
  and what must never happen (a row jumping under the pointer, a click that does
  nothing, Stop that silently fails)?
- **Respond at once.** Input changes state immediately: Stop shows "Stopping…"
  the moment it's clicked.
- **Prove it before showing it.** In the `mop` Space (a cua macOS 26 VM), with
  real servers (`npm run dev`, `python3 -m http.server`), at real speed,
  including fast repeats.

## Product rules

- Urchin only looks. The one thing it changes is a process the user stops.
- It sees TCP ports in the listening state that belong to the user's own
  processes. No permission prompt, no admin password, ever.
- A **server** is a command and every port it listens on: IPv4 and IPv6, a
  debugger port, worker processes sharing its socket. One server is one row,
  showing its first port and how many more ("+1"); a click opens the first.
- A server is a **dev server** when it works in a project folder (inside the
  user's home folder, but not the home folder itself) and listens on a port from
  1024 to 49151 (below that are system ports; above, macOS hands ports out to
  apps for their own use). Every other server is an **other port**.
- A dev server is named by its project: the nearest folder, from its working
  folder up, that holds a `.git` (a repository or a worktree), or else the working
  folder itself. Two servers in one project are two rows with the same name; the
  process and port tell them apart.
- A row shows the project, the process and how long it's been running in its
  largest unit ("node · 2 hours", or "just now" under a minute), and the port.
  An other port shows the process, and how long, or "macOS" for macOS's own.
- Rows sort by project, then port, so a server that restarts keeps its place and
  a new one lands where you'd look for it.
- Urchin looks every 2 seconds, so the panel and the menu bar count are never more
  than that behind.
- Up to 8 servers fit. Past that the list scrolls, with half a row showing, and
  "Show all ports" stays at the bottom. Long names end in an ellipsis; the port
  never does.
- Clicking a row opens `http://localhost:<port>` in the default browser and
  closes the panel. Right-click has Open in Browser, Copy URL, Show in Finder
  (the project folder) and Stop.
- On hover, Copy URL and Stop take the port's place, so nothing on the row moves,
  and Copy URL turns into a check for a moment. They wait for the pointer to
  move, so a row sliding up under a resting pointer never puts Stop under it.
- Stop ends the whole command, as Ctrl-C would in its terminal, so a watcher
  like nodemon can't bring it back. It never touches the terminal or agent that
  ran the command, or a server running beside it. There's no confirmation: the row says "Stopping…" at once and
  goes when its ports close. A stopping row ignores clicks, so a double-clicked
  Stop never opens the server it's stopping. Still listening after 3 seconds, it says "Didn’t
  stop" and offers Force Stop (`SIGKILL`).
- Other ports open and copy, but never stop: what holds them (Postgres, Docker,
  macOS) would start them straight back, or break.
- The menu bar shows the urchin, with the number of dev servers beside it; with
  none, the urchin alone. Other ports never count. While the panel is open the
  count holds still, and catches up when it closes.
- Escape closes the panel, like a menu.
- "Show all ports" adds the other ports below the dev servers, quieter, and says
  how many there are ("2 more"). It's remembered.
- The ••• menu holds Open at Login, Check for Updates…, About Urchin and Quit Urchin.
  There's no Settings window and no onboarding: the panel is the whole app.
- Nothing leaves the Mac. The only network use is Sparkle's update check.

## Architecture

```
Urchin/
  App/       entry point, the menu bar item, the ••• menu, Sparkle
  Ports/     the scan, the dev server rule, naming, Stop (no SwiftUI)
  Panel/     the panel, its rows, Theme
  AppIcon.icon
UrchinTests/
```

- The scan turns libproc into plain values (pid, port, process name, working
  folder, start time). The dev server rule, naming and order are plain functions
  on those values; that's where the tests live.
- `Ports/` never imports SwiftUI. Views never call libproc, send signals, or touch
  the pasteboard or `NSWorkspace`; they call the model.
- One owner per piece of state: the ports model owns the list and what's
  stopping. The system owns "Open at Login", read from `SMAppService` each time
  and never stored.
- `@Observable` models, main actor by default. The scan runs off the main actor.
- Dependencies: Sparkle. Anything else is discussed first.

## Design system

- The panel has the system's own background, the glass of a `MenuBarExtra`
  window, like Control Center's. Urchin never draws one.
- System fonts and semantic colors only: SF Pro for text, SF Mono for ports.
  The user's accent color, never a brand one.
- The brand colors (Ink `#2E2E36` to `#0B0B0F`, Silver `#FFFFFF` to `#CFD0D8`)
  belong to the app icon and the website, never the app's UI.
- Every size and spacing in a view comes from `Panel/Theme.swift`. A raw number
  in a view is a bug (0 is fine).
- Rows come and go with a quick fade, and none under Reduce Motion. Hover and
  presses change at once.

## Naming

One name per concept, in code and in copy: **server** (a command and its
ports), **dev server** (one with a project), **other ports**, **project** (what a dev server is named by),
**the panel**, **the menu bar count**, **Stop** and **Force Stop**.

Copy is plain and short: what happens, in everyday words, the same wording
wherever the same thing appears. No em dashes, no cute lines, no "Are you
sure". Say "Nothing running", not "Oops! Something went wrong."

## Code style

- Comments explain why, not what. Most code needs none.
- Prefer a plain function to a type, and a type to a protocol.
- Mark a deliberate shortcut with a `// ponytail:` comment naming its limit and
  the upgrade path.

## Testing

- Swift Testing. A test states a rule of the app a user would notice breaking:
  which servers are dev servers, how a project is named, one row per server,
  the order, Stop then Force Stop.
- The rules are tested on made-up values and temp folders, with an injected
  clock. One test proves the scan against a real listener it starts and stops
  itself; no test touches any other process.
- No UI or snapshot tests.
- By hand, in the `mop` Space: upload the Debug build to `/Applications/Urchin.app`
  and `chmod +x` its `Contents/MacOS` files (the upload drops the execute bit).
- Against real servers without the UI, build `Ports/` with a scratch `main.swift`:
  `swiftc -default-isolation MainActor Urchin/Ports/*.swift main.swift`. Signal only
  processes you started.
- Run: `xcodebuild test -project Urchin.xcodeproj -scheme Urchin -destination 'platform=macOS'`

## Project

- The Xcode project uses synced folders: a new file under `Urchin/` or `UrchinTests/`
  is in the build automatically. Edit `project.pbxproj` only for build settings
  and packages.
- Swift 6 language mode, main actor by default. Not sandboxed (the sandbox can't
  see other processes), hardened runtime, no Dock icon.
- Unit tests run inside the app, so it starts no scanning and no Sparkle under
  XCTest.

## Workflow

- Alex authors every commit. Claude never commits, tags, pushes or opens a PR:
  it finishes the change, checks that it builds and the tests pass, and hands
  over what changed with a suggested commit message (no co-author line).
- Until the first release, commits go straight to `main`. After it, one branch
  and one PR per change, and `main` stays release-ready.

## Releasing

- Alex runs `./release.sh X.Y.Z` on a clean, synced `main`. It sets the version,
  bumps the build number, tags with the release notes and pushes. The tag runs
  `release.yml`: the tests, a Developer ID archive, notarization of the app and
  the DMG, Sparkle's signature, a GitHub Release, and the update feed.
- The feed is `https://downloads.urchin.awln.dev/appcast.xml`, on the `gh-pages`
  branch, with `changelog.json` beside it for the website. The domain is a
  Cloudflare CNAME to GitHub Pages, DNS only.
- Release notes are the tag message, in Urchin's voice: one plain line, then short
  bullets. No em dashes. Claude drafts them; Alex approves them.
- Signing material lives in the repo's Actions secrets, never in a file.
  Sparkle's private key is also in the login keychain, under the `urchin` account;
  its public half is in `Info.plist`.
- Only Release builds start Sparkle, so a development build never updates
  itself.
- A failed release is fixed with a new version number, never a moved tag.

## Platform facts

Verified on this machine, the older ones while building Pluck, the app this
repo replaces.

- **Login items.** `SMAppService.mainApp.register()` registers the app where it
  is, a debug build included, and macOS shows "Login Item Added". Don't read
  login items with `sfltool` in tests: it can ask for an admin password.
- **The app icon is an Icon Composer file.** `Urchin/AppIcon.icon` is built straight
  into `Assets.car` and `AppIcon.icns`; its name is the
  `ASSETCATALOG_COMPILER_APPICON_NAME`. A build path macOS saw before it had an
  icon keeps the cached one until `lsregister -f` on the app.
- **The menu bar icon is a template image.** An SVG marked template in the asset
  catalog, so macOS colors it for light and dark menu bars.
- **The user's accent color wins.** A system-wide accent other than multicolor
  overrides the app's AccentColor in native controls.
- **CI's compiler is older.** GitHub's macOS runner has Xcode 26.6 (Swift 6.3),
  which crashes generating the thunk for a main-actor method passed straight as
  a `Binding` setter (`set: model.method`). Write the closure
  (`set: { model.method($0) }`).
- **A SwiftUI `Menu` in the panel goes stale.** It kept the login checkmark
  from before a change, and left out ⌘Q, until something redrew it. The •••
  menu is an `NSMenu` built on each click. (Checked in the `mop` Space,
  2026-12-05.)
- **The panel floats above About.** A `MenuBarExtra` window stays open over the
  About panel; dismiss it first (`dismiss` from the environment).
- **Testing in the VM.** cua's instant click highlights a menu item but doesn't
  choose it: press Return. It also jumps the pointer without moving it, so hover
  stays where it was; move the pointer to test hover. Don't script any app there
  with `osascript`: System Events and Safari both ask for Automation. A state
  that lasts under a second shows up in a `screencapture -x -R` loop run in the
  VM, not in cua's screenshots.
- **A `MenuBarExtra` window moves when its label changes width.** With the panel
  open, the count going from 1 to none, or 10 to 9, slid the panel 12 to 15 pt
  sideways. Hence the held count. Image and Text side by side work as the label.
- **The panel needs focus for Escape.** Its window is key when it opens, but
  nothing in it has focus, so `onExitCommand` waits for a click or Tab. The
  panel takes focus in `onAppear`, which runs on every open, as `onDisappear`
  does on every close. (Checked in the `mop` Space, 2026-12-05.)
- **libproc needs no permission for the user's own processes.** `proc_pidinfo`
  and `proc_pidfdinfo` give each one's listening TCP ports, working folder
  (`PROC_PIDVNODEPATHINFO`), start time and process group. Other users'
  processes just return nothing. A full scan takes about 4 ms here (1,400
  processes) and under 1 ms in the VM. (Checked 2026-12-05.)
- **What listens on a dev Mac.** `limactl` holds :53 with a project as its
  working folder, hence the 1024 floor. Claude Code listens above 49151, working
  in the project, hence the ceiling. Control Center holds :5000 and :7000 on
  IPv4 and IPv6. Process names can be an app's: `python3` from the Command Line
  Tools is "Python", Discord's is "Discord Helper (Renderer)".
- **Process groups.** A command Claude Code runs in the background leads its own
  process group, with no terminal; Claude Code is in another. An interactive
  shell gives each job its own group too. A non-interactive one (`sh -c 'a &'`,
  as cua's `space_bash` runs) has no job control, so its background commands
  share the shell's group: signalling a group can reach whatever ran the server.
- **Rows in a `MenuBarExtra` window get hover, clicks and right-click menus.**
  `onHover`, `onTapGesture` and `.contextMenu` all work, and choosing from the
  context menu leaves the panel open. (Checked in the `mop` Space.)
- **What Stop signals.** From each of the server's processes, up through parents
  in the same process group that run nothing else, and everything below. It
  takes `npm exec` and nodemon, uv and uvicorn's reloader, and the wrapper shell
  Claude Code gives each command; never Claude Code, an interactive shell, or a
  sibling. A Terminal job and a background job (`&`) end exactly as Ctrl-C
  ends them, and the shell lives on.
- **Stop is Ctrl-C, then `SIGTERM`.** `SIGTERM` to every process at once hung
  `uvicorn --reload` under uv: uv forwards it, the reloader took a second signal
  inside its handler for the first and deadlocked, and only `SIGKILL` ended it.
  `SIGINT` to every process is what a terminal sends, and supervisors expect it.
  Two things survive it: a command a non-interactive shell ran with `&` (it
  ignores `SIGINT`), and a script's loop around `python3 -m http.server` (Python
  exits 0 on Ctrl-C, so the loop starts it again). Both end on the `SIGTERM` a
  second later. A loop typed at an interactive prompt runs in the shell itself,
  which Stop never touches: it starts the server again after every signal,
  `SIGKILL` included, so the row says "Didn't stop", as Ctrl-C in that terminal
  would fail too. (Checked on this Mac and in the `mop` Space, 2026-12-05.)
- **Real servers, through the panel.** Vite under npm, Next.js under pnpm and
  `uv run uvicorn --reload` from Terminal tabs and an agent-style session,
  nodemon with `--inspect` as a background job: each is one row named by its
  project ("next-server" for Next.js, ":3001 +1" with the debugger), and Stop
  ends the whole command within a fraction of a second, and leaves alone the
  shell that ran it and a server in the same process group. (Checked in the
  `mop` Space, 2026-12-05.)
- **A process's first argument names it as typed.** `KERN_PROCARGS2` reads it
  for the user's own processes: "claude" where the executable is named for its
  version. Xcode's `python3` still says "Python", hence lowercase names for dev
  servers. Next.js retitles itself "next-server (v…)".
