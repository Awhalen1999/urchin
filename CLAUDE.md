# CLAUDE.md

Urchin is a free macOS menu bar app that lists the dev servers running on this
Mac, by project, so you can open, copy, stop and start them. It does one thing:
it's where your dev servers are, whoever started them.
SwiftUI + AppKit, macOS 26+, distributed as a notarized DMG with Sparkle.

Alex is the designer and PM, and authors every commit. Claude is the tech lead
and owns the code end to end, up to the commit.

## Principles

1. **Simple beats clever.** The smallest readable solution that works. No
   abstraction with one implementation, no config for a value that never changes,
   no scaffolding for later.
2. **Native first.** `MenuBarExtra`, system menus, `Toggle`, the standard About
   panel, the system's text font and colors. The rows are the only thing drawn by hand.
3. **Linear behavior.** One owner per piece of state, no state that can
   contradict another.
4. **The system is the truth.** What's running is what's listening right now, never
   remembered. The one thing Urchin saves is the saved servers: a name, a folder and a
   command each. No database, no history.
5. **One thing perfectly.** A feature that dilutes the core gets cut, not
   half-built.
6. **Invisible interactions.** Nobody ever waits on an animation.

## Designing an interaction

- **Write the moment down first.** What is the user doing, what do they expect,
  and what must never happen (a row jumping under the pointer, a click that does
  nothing, Stop that silently fails)?
- **Respond at once.** Input changes state immediately: Stop shows "Stopping…"
  the moment it's clicked.
- **Prove it before showing it.** In the `urchin` Space (a cua macOS 26 VM), with
  real servers (`npm run dev`, `python3 -m http.server`), at real speed,
  including fast repeats.

## Product rules

- Urchin only looks. It changes two things: a process the user stops, and one they
  start.
- It sees TCP ports in the listening state that belong to the user's own
  processes. No permission prompt, no admin password, ever.
- A **server** is a command and every port it listens on: IPv4 and IPv6, worker
  processes, a debugger. One server is one row, showing its first port and how
  many more ("+1"); a click opens the first. A debugger's port (9229 to 9239)
  comes last, and ports above 49151 only count when there's no other.
- A command Urchin started may have no port, like `docker compose up`, whose ports
  are Docker's. Still going after 10 seconds, it's running: its row has no port, and
  a click shows its log. A port that opens later shows up as usual.
- A server is a **dev server** when it works in a project folder (inside the
  user's home folder, but not the home folder itself) and listens on a port from
  1024 to 49151 (below that are system ports; above, macOS hands ports out to
  apps for their own use), or when Urchin started it. Every other server is an
  **other port**, and so is an MCP server, which belongs to an agent.
- A dev server is named by its project: the nearest folder, from its working
  folder up, that holds a `.git` (a repository or a worktree), or else the working
  folder itself. Two servers in one project are two rows with the same name; the
  process and port tell them apart.
- **Saved servers** are the ones the user added. Adding a folder adds every project
  with a `dev` script in it, up to two folders down, with the command its
  lockfile says ("pnpm dev"). A project picked again is added again, for another
  command: "shop 2", with the first one it isn't using. + on a running server adds
  that one: with its script, or else the command that was typed, to check in the window.
- The panel has three sections, and a server is in one of them: **Running**,
  **Saved** (the saved servers that aren't), and **Other ports**. One you start says
  "Starting…" where it is and moves up into Running once it's up; one you stop moves
  back down once it's stopped. A restart stays where it is throughout.
- A running row shows the name, the process and how long it's been running in
  its largest unit ("node · 2 hours", or "just now" under a minute), and the
  port. A saved server shows its name and command. An other port shows the
  process, and how long, or "macOS" for macOS's own.
- Rows sort by name, then port, so a server that restarts keeps its place and
  a new one lands where you'd look for it.
- A click starts a stopped server, once: it says "Starting…" until it opens a
  port, or has gone 10 seconds without one. Ending within 10 seconds, it says "Didn’t
  start", or "Finished" when it ended without an error, as `docker compose up -d` does,
  and offers Show Log. A folder that's gone says "Folder not found" and offers Edit….
- How it ended stays on its row until the panel closes. If it happens while the
  panel is closed, it's there the next time it opens.
- Starting never opens the browser, and servers keep running when Urchin quits.
- A server started elsewhere, by an agent or in a terminal, is still the saved one when
  it works in the same folder. With two there, it's the one running its script, and one
  running another script has a row of its own. Restart moves it to Urchin.
- What Urchin starts writes to `~/Library/Logs/Urchin/<name>.log`, emptied on each
  start. Show Log opens it in Console, or in the terminal picked under Show Logs In, which
  follows it through a restart. Ctrl-C there, or closing it, ends the log and never the
  server. If that terminal is deleted, it's Console again.
- **Saved Servers** is the one window: add, duplicate, edit and remove. Edits save as
  they're typed, and it says "Saved automatically". The ••• menu opens it too, without
  adding anything. The command field suggests the folder's scripts that start something,
  and `docker compose up` when it has a compose file.
- Under the command is one quiet line: what the server is doing, or why it can't start
  ("Command not found: pnpm", "Script not found: dev"). It's only what can be told
  without running it, it stays quiet when it isn't sure, and it never holds back Start.
- Removing a server asks first, and says no files are deleted. "Don’t ask
  again" is remembered.
- Urchin looks as the panel or the window opens, then every second while either is
  open. Closed, it does nothing, except to see a start or a stop through.
- Past 480 pt the list scrolls, and "Show other ports" stays at the bottom. Long
  names and commands end in an ellipsis; the port never does.
- Clicking a running row opens `http://localhost:<port>` in the default browser and
  closes the panel. Right-click has the rest, in one order: Open in Browser and
  Copy URL (or Start), Show in Finder, Show Log, Restart, Stop, Edit…, Remove…
  (or Save Server).
- On hover, Copy URL and Stop take the port's place (with + before them, if it
  isn't saved yet), so nothing on the row moves, and Copy URL turns into a check
  for a moment. They wait for the pointer to move, so a row sliding up under a
  resting pointer never puts Stop under it.
- Stop ends the whole command, as Ctrl-C would in its terminal, so a watcher
  like nodemon can't bring it back. It never touches the terminal or agent that
  ran the command, or a server running beside it. There's no confirmation: the
  row says "Stopping…" at once and goes when its ports close. A stopping row
  ignores clicks, so a double-clicked Stop never opens the server it's stopping.
  Still listening after 3 seconds, it says "Didn’t stop" and offers Force Stop
  (`SIGKILL`). A command Urchin started is stopped once it has ended, not just closed its
  ports, and one without a port gets 10 seconds more: Docker takes that long to stop a
  container.
- Other ports open and copy, but never stop: what holds them (Postgres, Docker,
  macOS, an agent) would start them straight back, or break.
- The menu bar shows the urchin alone, with no count.
- Escape closes the panel, like a menu.
- "Show other ports" adds the other ports below the dev servers, quieter, and says
  how many there are. It's remembered.
- The ••• menu holds Saved Servers…, Open at Login, Show Logs In, Check for Updates…, About
  Urchin and Quit Urchin. There's no Settings window and no onboarding.
- An update found while you're in another app waits in the ••• menu: a dot on •••, and
  "Update to 1.1.0…" in place of Check for Updates…. Found right after launch, or by
  Check for Updates…, Sparkle's own window opens.
- Nothing leaves the Mac. The only network use is Sparkle's update check.

## Architecture

```
Urchin/
  App/       entry point, the menu bar item, the ••• menu, Sparkle
  Ports/     the scan, the dev server rule, saved servers, Start and Stop (no SwiftUI)
  Panel/     the panel, its rows, Theme
  Window/    the Saved Servers window
  Fonts/     JetBrains Mono and its license
  AppIcon.icon
UrchinTests/
Info.plist   Sparkle's settings and where the font is; Xcode adds the rest
notes.md     the next release's notes
scripts/     release.sh and the install window
```

- The scan turns libproc into plain `Listener` values. `Server` groups them by
  command, `SavedServer` is one of the user's, and `Row` joins the two. The dev
  server rule, naming, joining and order are plain functions on those values;
  that's where the tests live.
- Urchin finds what it started by a label, not by remembering a pid: it sets
  `URCHIN_SERVER` to the saved server's id in the command's environment, and the
  scan reads it back. The scan reads what listens, and what writes to one of Urchin's
  logs, which is how it sees a command without a port.
- `Ports/` never imports SwiftUI. Views never call libproc, send signals, or touch
  the pasteboard or `NSWorkspace`; they call the model.
- One owner per piece of state: the ports model owns what's running, the saved servers
  (`~/Library/Application Support/Urchin/servers.json`), and one activity per row
  (starting, stopping, or how it ended). The system owns "Open at Login", read
  from `SMAppService` each time
  and never stored.
- `@Observable` models, main actor by default. The scan runs off the main actor,
  except the first as the panel opens, so it's never drawn with what was running last time.
- Dependencies: Sparkle. Anything else is discussed first.

## Design system

- The panel has the system's own background, the glass of a `MenuBarExtra`
  window, like Control Center's. Urchin never draws one.
- SF Pro for text, JetBrains Mono for ports and commands.
- Semantic colors only, and the user's accent color, never a brand one. The one
  exception is the green, `#30D158` in light and dark.
- The brand colors (Ink `#2E2E36` to `#0B0B0F`, Silver `#FFFFFF` to `#CFD0D8`)
  belong to the app icon and the website, never the app's UI.
- The green is only for what's running. The check after Copy URL looks like any other
  button, and the window's selection and the update dot are the user's accent color.
- The window is the system's own: `NavigationSplitView`, a grouped `Form`, its buttons in
  the title bar, no title.
- Every size and spacing in a view comes from `Panel/Theme.swift`. A raw number
  in a view is a bug (0 is fine).
- Rows come in with a quick fade and go at once, so nothing fades over what takes
  its place. No fade under Reduce Motion. Hover and presses change at once.

## Naming

One name per concept, in code and in copy: **server** (a command and its
ports), **dev server** (one with a project), **saved servers** (`SavedServer` in code),
**other ports**, **project** (what a dev server is named by), **the panel**,
**Start**, **Restart**, **Stop** and **Force Stop**.

Copy is plain and short: what happens, in everyday words, the same wording
wherever the same thing appears. It's a **server** when it's something you run, and a **port**
only when it's the number, or something else holding one. What went wrong reads "Command not
found: pnpm". Never "your" or "yours". No em dashes, no cute lines, no "Are you
sure". Say "Nothing running", not "Oops! Something went wrong."

## Code style

- Comments explain why, not what. Most code needs none.
- Prefer a plain function to a type, and a type to a protocol.
- Mark a deliberate shortcut with a `// ponytail:` comment naming its limit and
  the upgrade path.

## Testing

- Swift Testing. A test states a rule of the app a user would notice breaking:
  which servers are dev servers, how a project is named, one row per server,
  which saved server a running one is, the order, Start, Stop then Force Stop.
- The rules are tested on made-up values and temp folders, with an injected
  clock. One test proves the scan against a real listener it starts and stops
  itself; no test touches any other process.
- No UI or snapshot tests.
- By hand, in the `urchin` Space, which has real projects in `~/development`: zip the
  Debug build, upload it and `ditto -xk` it into `/Applications` (a plain upload
  drops the execute bit).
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
  The exception is `urchin-updates`, which Claude commits and pushes, also without one.
- Commits go straight to `main`, which stays release-ready. No branches or PRs.

## Releasing

Koi's way: built on this Mac, tested, then published. No GitHub Actions, no secrets on
GitHub.

1. Claude sets `MARKETING_VERSION` (twice, Debug and Release) and drafts `notes.md`: a header
   line, then one or two short bullets saying what a user would see, plain, no em
   dashes. Alex approves the notes, commits and pushes.
2. `scripts/release.sh` runs the tests and makes `dist/urchin.dmg`, signed with the
   Developer ID and notarized, and `dist/appcast.xml`. It publishes nothing, and refuses to
   run unless `main` is clean and pushed. The build number is the commit count.
3. Test the DMG in the `urchin` Space, as a download, then as an update from the version
   before.
4. Once Alex says the notes are good, a GitHub Release `v<version>` with `dist/urchin.dmg` and
   `notes.md`. The file is always `urchin.dmg`: the download address points at it.
5. Then the `urchin-updates` repo: `dist/appcast.xml` over `public/appcast.xml`, and the notes on
   top of `public/changelog.json`. Pushing it is what offers the update to installed
   copies, so it goes last.

- `urchin-updates` (`~/development/urchin-updates`) is a Cloudflare Worker that only serves files:
  `update.urchin.awln.dev` has the feed, and `download.urchin.awln.dev` goes to the latest DMG.
- Signing needs three things in the login keychain: the Developer ID certificate, the
  notarytool profile `notarization`, and Sparkle's private key under the account `urchin`. The public
  half is in `Info.plist`. Without the private key no installed copy can update, so Alex
  keeps a backup.
- Only Release builds start Sparkle, so a development build never replaces itself.
- The install window is `scripts/dmg/`: `background.png` is `background.html` through headless Chrome
  (`--headless=new --hide-scrollbars --force-device-scale-factor=2 --window-size=760,400
  --screenshot=…`), then `sips -s dpiWidth 144 -s dpiHeight 144`. `dsstore` holds the icons'
  places and finds the picture on a volume named `Urchin`; Koi's `CLAUDE.md` says how to
  edit one.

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
- **A SwiftUI `Menu` in the panel goes stale.** It kept the login checkmark
  from before a change, and left out ⌘Q, until something redrew it. The •••
  menu is an `NSMenu` built on each click. (Checked in a cua Space,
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
  open, a count going from 1 to none, or 10 to 9, slid the panel 12 to 15 pt
  sideways. One reason there's no count.
- **What changes in `onAppear` animates as the panel opens.** The rows are right in the first
  frame, but faded and slid into place, hence `disablesAnimations`. (Checked frame by
  frame in the `urchin` Space, 2026-12-24.)
- **The panel needs focus for Escape.** Its window is key when it opens, but
  nothing in it has focus, so `onExitCommand` waits for a click or Tab. The
  panel takes focus in `onAppear`, which runs on every open, as `onDisappear`
  does on every close. (Checked in a cua Space, 2026-12-05.)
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
  context menu leaves the panel open. (Checked in a cua Space.)
- **A row leaves at once with `.opacity.animation(nil)`.** `.identity` as the removal keeps it, solid,
  until everything else has finished moving. (Checked in the `urchin` Space, 2026-12-24.)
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
  would fail too. (Checked on this Mac and in a cua Space, 2026-12-05.)
- **A label in the environment finds what Urchin started.** Every process under the
  command inherits it, it survives Urchin quitting, and `KERN_PROCARGS2` reads it
  back. macOS hides the environment of its own programs (`/usr/bin/ruby`), so those are
  found by the process group they share with the command.
- **Docker holds its containers' ports.** With Colima it's one `ssh` process, whatever the
  container, so `docker compose up` never listens on anything. It ends about 10 seconds
  after Ctrl-C when a container ignores `SIGTERM`. (Checked on this Mac, 2026-12-24.)
- **What a command leaves behind on purpose keeps its label.** A daemon leads a session of
  its own under `launchd`, and Ctrl-C wouldn't end it, so the scan drops its label. (Checked
  with a detached Node process, not with Colima starting up.)
- **A `TextField` writes back more than once.** SwiftUI set the same text up to 7 times
  for one edit, so a binding that reads a captured value undoes the edit: choosing a
  suggestion did nothing. The form's binding reads the server afresh. (Checked in the
  `urchin` Space, 2026-12-24.)
- **`Process` starts a command as a job.** Each gets a process group of its own, a
  missing folder throws, and it outlives Urchin. `$SHELL -ilc` gives it the PATH a
  terminal has. Its input is an unlinked FIFO opened for reading and writing:
  esbuild's watcher ends when its input closes, and that never does. Checked with
  Astro, Next.js, wrangler, uvicorn under uv and esbuild, whose logs have no
  color codes. (Checked in the `urchin` Space, 2026-12-23.)
- **wrangler is one command and many ports.** `wrangler dev` listens on 7 ports from 3
  of its 8 processes, most of them above 49151. Signalling only the one on 8787
  left the other 7 processes running, hence joining a parent and its children.
- **A second Next.js in one folder opens a port, then gives up.** Hence "Didn’t
  start" also covers ending just after a start.
- **Plain `NSApp.activate()` is refused from the panel.** The window opens in front but
  without the keyboard; `activate(ignoringOtherApps:)` works. When the window
  closes, `NSApp.hide` gives the keyboard back to the app before it. (Checked in the
  `urchin` Space, 2026-12-23.)
- **Read a process's ports in a fixed order.** A Swift `Set` comes out in a different
  order each time, which made every scan look like a change and redrew everything.
- **Real servers, through the panel.** Vite under npm, Next.js under pnpm and
  `uv run uvicorn --reload` from Terminal tabs and an agent-style session,
  nodemon with `--inspect` as a background job: each is one row named by its
  project ("next-server" for Next.js, ":3001 +1" with the debugger), and Stop
  ends the whole command within a fraction of a second, and leaves alone the
  shell that ran it and a server in the same process group. (Checked in a
  cua Space, 2026-12-05.)
- **A process's first argument names it as typed.** `KERN_PROCARGS2` reads it
  for the user's own processes: "claude" where the executable is named for its
  version. Xcode's `python3` still says "Python", hence lowercase names for dev
  servers. Next.js retitles itself "next-server (v…)".
- **A terminal is an app that opens `public.unix-executable`.** On this Mac that's exactly
  Terminal and cmux; Ghostty, iTerm2 and WezTerm declare it too. Each opens a `.command` file
  by running it, so there's no code for any one of them. Ghostty asks "Allow Ghostty to
  execute…?" every time, and has no setting for it. (Terminal and cmux checked in the `urchin`
  Space, the rest read from their source, 2026-12-28.)
- **Sparkle hides an update it finds in the background.** For an app with no Dock icon it
  opens the window behind the others, so Urchin takes over and shows it in the ••• menu.
  (Checked in the `urchin` Space, 2026-12-23.)
- **Testing an update without the public feed.** In the VM, serve `dist/` with `python3 -m http.server
  9000`, point the feed's `enclosure` at `http://127.0.0.1:9000/urchin.dmg`, and `defaults write
  dev.awln.urchin SUFeedURL http://127.0.0.1:9000/appcast.xml`. The released app takes it as it is, and
  checks the real signature. Setting `SULastCheckTime` a day back, less 40 seconds, makes the daily
  check run 40 seconds after launch. (Checked with 1.0.0 to 1.0.1, 2026-12-24.)
- **The Developer ID certificate runs out on 2027-02-01.** It came from Apple's old
  authority, which ends that day. What it has signed keeps working, because the signature is
  timestamped; the next release needs a certificate from the G2 authority, and those last a year.
  Both have the same name, so remove the old one or `codesign` calls it ambiguous.
