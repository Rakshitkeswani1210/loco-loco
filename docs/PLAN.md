# Loco Loco: plan

A native macOS menu bar app. The icon shows how many local dev servers are running. Click it to see them, stop them, and bring back ones you stopped.

Flow images: `docs/flow/iteration-2/flow.png` (the board) and `docs/flow/iteration-2/01…15.png` (one per state). Iteration 1, the native menu look, is in `docs/flow/iteration-1/`.

## Decided

- Name: Loco Loco.
- The count shows next to the icon. "Show count in menu bar" in Settings turns it off.
- Stop all… stays, with one confirmation: "Stop all 2 servers?", or "Stop 1 server?" for one.
- History keeps 30 days of stopped servers on the Mac. "Keep history" offers 7, 30 or 90 days. (It was 20 servers, with 10, 20 or 50 on offer, until a count ran out in under 3 days.)
- The context menu has both Open in Terminal and Open in Cursor.
- Iteration 2 is built as drawn: the history group is called Stopped, and the panel is solid, with glass only on the menus. The UI can be tweaked later.
- Later, on Oct 13: the settings moved from the ··· menu to a Settings window, which adds Appearance (System, Light or Dark) and a Transparent background switch that puts the panel on Liquid Glass.

## Direction (Iteration 2)

Cleaner, after Notion and Linear. The references, from Mobbin:
- Linear, grouped list (a header with a count over quiet rows): https://mobbin.com/screens/610d34b6-6ad8-45ab-80fb-2107b31ed01e
- Linear, filter dropdown (a solid surface, small type, no dividers): https://mobbin.com/screens/ed670cda-0527-4716-a1a6-0159f12c4f42
- Linear, ··· menu: https://mobbin.com/screens/f71cec1e-a119-485b-9164-969169030e1a
- Linear, preferences: https://mobbin.com/screens/8720abc2-c855-44ee-911d-bc15fc1707eb
- Notion, page ··· menu (settings as toggles in a menu, not a window): https://mobbin.com/screens/ce8877c5-606b-43fd-80c4-d8f6286aaee4
- Notion, sidebar "··· More" (the rest, collapsed): https://mobbin.com/screens/0159ba7f-b03b-4b57-b6fe-d44d8ade6ac7

What changed from Iteration 1:
- The panel is a solid surface (white, or #252527 in dark) instead of glass.
- Two groups, **Running** and **Stopped**, each with its count in the header. "Stopped" replaces "Recent" because it says what the rows are.
- The port comes first, in a fixed column, so the names line up.
- A ··· button on the Running header opens a menu with Stop all…, Clear history…, Settings… and Quit.
- The context menu and the ··· menu stay real macOS menus, with the system glass and the accent highlight.

## The flow

| Frame | What happens |
|---|---|
| 1 | The menu bar shows the server icon and the count (10). |
| 2 | Click: **Running** (port, project, start time), then **Stopped** (port, project, stop time). Each header shows its count. |
| 3 | Hover a running row: Stop takes the place of the time. Click a row anywhere else to open it in the browser. |
| 4 | Stopping: the row dims and shows a spinner. |
| 5 | Stopped: the row moves to the top of Stopped with the time it stopped, and the count drops to 9. |
| 6 | Hover a stopped row: Restart. |
| 7 | Starting: back in Running, dimmed, with a spinner. Same folder, same command, in the background. |
| 8 | Running again, with the new start time. |
| 9 | Didn't start: the row goes back to Stopped, and the reason takes the place of the time, in red. |
| 10 | Hover it: Show log and Restart. |
| 11 | Right-click: Open in browser, Copy URL, Restart, Stop, Show in Finder, Open in Terminal, Open in Cursor, Show log. A stopped server also gets Remove from history, last, after a separator. |
| 12 | Still running after 5 seconds: Force stop. |
| 13 | After Stop all: "Nothing running". Stopped shows the 5 latest, and the rest sit under More. |
| 14 | The ··· menu: Stop all…, Launch at login, Show count in menu bar, Show app and macOS servers, Group by project, Keyboard shortcut… (with the current keys on the right), Keep history (10, 20 or 50 servers), Clear history…, Quit Loco Loco. Since replaced: the ··· menu is Stop all…, Clear history…, Settings… and Quit, and the rest live in Settings (see Settings below). |
| 15 | Dark appearance. |

**Rules every frame follows**
- The count is the number of servers with an open port. A stopping server still counts. A starting one counts once its port opens.
- A busy row (stopping or starting) is dimmed and shows a spinner.
- Long names are cut in the middle, the way Finder cuts file names, so they end before whatever is on the right: the time, a reason or the buttons. The help tag shows the full name and folder.
- A row moves to its new section as soon as its server stops or starts. A row that slides under a still pointer shows no buttons until the pointer moves, so a second click can't stop the next server.

## Projects (Iteration 3, Mac only)

Each row shows which project it belongs to, so he knows where to look. Approved on Oct 14 from `projects-ui.png`: tinted labels, newest first, grouping as a toggle, rename allowed, panel 360pt.

- The label sits before the time, right-aligned: 11pt medium, 18pt tall, 6pt side padding, 5pt corners, up to 104pt wide with a tail ellipsis. The time keeps at least 60pt, so labels line up from row to row and stay put when hover shows the buttons.
- Five tints: blue, green, purple, orange and teal, with darker ink in light mode and lighter ink in dark mode so the text passes 4.5:1. Increase Contrast makes the tint 1.5 times stronger and pushes the inks further, so every label passes 6.5:1. A project gets the least-used tint the first time it shows up in history, and keeps it. From the sixth project on, tints repeat.
- The project folder: a git worktree belongs to its main repo. Then it is the first folder below Documents, Desktop, Downloads or another folder that holds projects, else the first folder in the home folder. Loose servers in Documents itself, or outside the home folder, have no label. Trailing spaces in folder names are dropped from the label.
- Running is sorted newest first. Stopped stays in the order servers stopped.
- Group by project (Settings, off by default): running servers sit under a 26pt header with the project's label, 4pt between groups. Rows inside a group drop their label. Groups follow their newest server. Servers with no project go last, under a grey "Other", which shows only when there is at least one project group. Arrow keys move through the rows and skip the headers.
- Rename project… (last in the context menu): an alert with a text field. The new name applies to every server in that folder and keeps the tint. An empty name, or the folder's own name, goes back to the folder name. Renaming two folders to the same name puts them in one group.

## Previews, needs and project lines (Iteration 4, Mac only)

Approved on Nov 2 with every proposed answer, from a plan page with mocks of eight states (hover card, a stopped deck's card, restart after a reboot, starting in order, a need that fails, project actions, the Needs menu, an API's card).

- **Preview card.** Half a second on a row opens a card 8pt to the left of the panel (right when there's no room), level with the row: a 288 × 180 snapshot of the page, its title and URL, then "Needed by" and "Needs" with Running or Stopped on each line. Moving to another row swaps it at once. Space opens it for the row picked with the arrow keys. The card uses the panel's own surface, so it follows Light, Dark and Transparent background. "Show previews" in Settings turns it off, and no snapshots are taken.
- **Snapshots.** An offscreen web view loads the page a minute after a server comes up, one page at a time, waits until its requests go quiet (2 to 10 seconds), and saves a 640 × 400 PNG to `~/Library/Caches/Loco Loco/Snapshots/`. A script lets the page read only: fetch, XHR, beacons and forms can't POST, PUT, PATCH or DELETE, so a snapshot never writes data. When the root answers with JSON, `/docs` is shown if it's a page (FastAPI), else the title is "JSON API". When a card shows a snapshot older than an hour, it's taken again. Loading a page can make a dev server compile it, so snapshots wait while any server is starting or stopping and for 5 minutes after macOS reports low memory, and skip servers whose saved command is a script. A stopped static server that never had one (`http.server`, `serve`, `http-server`, or a server handed a folder) is read straight from its folder's index.html, with nothing started. Never for app and macOS servers. Remove from history and Clear history delete them.
- **Needs.** Found in the start command, the shell script it runs (`bash x.sh`, one level), the `.env`, `.env.local`, `.env.development` and `.env.development.local` of its folder and project, and the running server's environment (only the ports are kept, never the values). Local URLs on localhost, 127.0.0.1, 0.0.0.0 and [::1] count; variables named *CORS* or *ORIGIN* don't, since they list who calls the server. On a real project this found two chains of three servers. The Needs submenu (right-click, after Stop) ticks what was found and lists the rest of the project; a tick by hand wins. History keeps a server that a kept one needs, past the limit.
- **Restart in order.** Restart starts what a server needs first, depth first, one at a time, each once the one before listens (up to 60 seconds). The others show "Queued" where the time goes. A need that's already listening is skipped. When one doesn't come up, it goes to Stopped with its reason and the rest say "Needs 8002" in red. The Restart button's help tag says what comes with it: "Restart with 8002 and 8090".
- **Project lines in Stopped.** Always grouped, whatever Group by project says. A project with two or more stopped servers is one line, drawn like a Running project header: its label at the row inset, the count, a chevron. Click, Return or → opens it to its 5 latest and a More; ← closes it. A line whose newest server didn't start opens by itself. Single servers stay rows with their label. The 5-line limit and More apply to lines and rows together.
- **Project actions.** Hovering a project label in Running shows Stop ("Stop 6 in Acme"), with no confirmation, like a row's Stop. Hovering a project line in Stopped shows Restart, which starts them in needs order and asks first when it's more than 5. Both are in the label's right-click menu, with Rename project….
- **Names.** A static server is named after the folder it serves: `--directory X` or `-d X` for `http.server`, the folder argument of `serve` and `http-server`. Entries already in history are renamed on the next scan.

## Hosted links (Iteration 5, Mac only)

Approved on Nov 3 with every proposed answer. A Local and Hosted tab row sits at the top of the panel, with the ··· button on it. The panel reopens on the last tab, and Tab switches.

- **Finding links.** Every Rayfin deploy writes `rayfin/.deployments.json` with the URL and date; `rayfin.yml` has the name, local ports and build folder. Spotlight finds every `rayfin/rayfin.yml` under `~/Documents` (a tenth of a second) on launch, hourly, and once Rayfin's logs go quiet after a deploy. A full walk of the folder (about 300,000 items, 3 seconds) runs at most once a day, or when Spotlight can't answer. Opening the panel rereads the known projects. Only those fields are read. `rayfin/.env`, `~/.rayfin/auth.json` and the keys in the deploy file are never kept. No network calls.
- **The list.** `links.json` keeps URL, name, folder, date and Fabric link, so a link outlives its folder. One row per URL, the newest deploy wins. Rows follow Group by project, newest deploy first, with no port. Click opens. Copy takes the date's place on hover and turns into a green check for a moment; ⌘C does the same. A project label's Copy takes all its links as hyperlinks.
- **Right-click.** Open in browser, Copy link, Copy name and link, Open in Fabric, Start local server (or Open localhost:<port>), Show in Finder, Rename…, Hide. A new deploy brings back a hidden link. Add link… in the ··· menu takes any link, with one on the clipboard filled in.
- **Local and hosted.** Matched by folder, then by a port in `rayfin.yml` other than Vite's defaults (5173, 5174). A link's card shows the local server, and a server's card shows its link, with Open and Copy hosted link in its menu.
- **Snapshots.** Hosted pages answer 401 when signed out, so the card shows the local build, taken once per deploy from `rayfin.yml`'s build folder. A small URL handler serves the folder, because a Next.js export asks for `/_next/…` from the root and loses its styles as plain files. With no build, the matching server's snapshot, else no picture.

## Pages and projects (Iteration 6, Mac only)

Replaces the rows, labels, project lines and preview card above. The approved screens are the "Final flow" on the Clover board `loco-loco-ui`.

- **Panel:** 752 × 534 in every state. Projects on the left, the ones with something open first. Their pages on the right, three across. It opens on Open now.
- **One page, one card:** `Pages` groups history by project and title, so another port or a copy of the folder isn't another card. Open copies each keep theirs, so each can be stopped. Jobs, services with no page and deleted folders come up only in search, when nothing else matches.
- **Names:** the page's title, without what a tool adds ("– Localhost – Clover", "- Swagger UI"). A title that says nothing gives way to the folder's name.
- **Opening:** a click starts a stopped page, waits until it answers, then opens it. When its port is taken, `Ports` moves the command to the next free one for that run. The saved command keeps its own.
- **Agents:** a server right under Antigravity, Codex, Claude, GitHub Copilot, Cursor or VS Code counts as yours even with no shell in between. Their extensions, language servers and MCP servers don't.
- **Clover:** its boards folder comes from its environment, so a board shows under its own project and restarts with the right boards.
- **Ask Copilot:** runs `copilot -p` with no tools, in an empty folder, on Claude Opus 5.5 at medium effort. It gets the question and each page's name, project and date, at most 200. The answer is page numbers and one sentence; a number that isn't in the list is dropped. It asks once before the first question.
- **Heading:** the place's name, with 24pt icon buttons across from it. A project has Start all when something is stopped and Stop all when something is open; Open now has Stop all; Hosted has none. While Start all works there's only Stop all, with "1 of 12 open" beside it. Search results and empty screens have no heading.
- **On a picture:** pointing at a page shows Stop on an open one and Copy link on a hosted one. Stop doesn't ask. The card says "Stopping", and after 5 seconds the button becomes Force stop.
- **Questions:** Stop all, Start all with more than 6 pages, and Remove from history ask in a small box inside the panel. Esc or a click elsewhere takes the question back. Return alone never answers it; an arrow key has to pick a button first. Clear history… still uses a standard alert.
- **Start all:** two at a time, in the order on screen, without opening tabs. It leaves out pages saved with a script that does more than start them, and there's none for No project. Two pages that want one port get one each. Stop all also calls off the ones still waiting or starting.
- **Order:** projects and pages keep their places while the panel is open, so nothing moves away from under the pointer. The order is taken again when it opens, and when you go to another window.
- **Octopus loops:** the octopus moves on four empty screens, from the Clover board `octopus-animations`: it reads (Copilot is looking), breathes in its sleep (Nothing open), waves the letter (Ask GitHub Copilot?) and tries the plug (Can't reach Copilot). `ArtMotion` moves parts of the same drawings, and Core Animation plays them. With Reduce Motion they are still. The other empty screens don't move.
- **Moving:** the empty part of the top bar drags the panel. Once moved, it floats over other windows but under their menus, closes only with its red button, the octopus, Esc, ⌘W or the shortcut, and opens in the same place, saved as `panelPlace`. At least 120 × 40pt of its top bar stays on a screen (`WindowPlace`). If that screen is gone, it hangs from the octopus until the screen is back. A double-click on the bar sends it back for good. Open without the keyboard, it looks for pages every 5 seconds instead of 2.
- **Close and minimize:** a moved panel has macOS's red and yellow buttons, from the Clover board `close-and-minimize`, and the octopus and tabs move 72pt right to make room. The third button stays gray, since the panel is one size. They're gray while you use another app, and color up with their signs under the pointer. Yellow or ⌘M puts the panel in the Dock, where it stops looking for pages as often, like a closed one. A click in the Dock, the octopus or the shortcut brings it back as it was. Under the octopus it's a menu, so it has no buttons and ⌘M does nothing.

## How it works

**Finding servers**
- Reads the process table directly through the system's libproc (no `lsof`, so it's cheap): every 2 seconds while the panel is open, every 10 seconds otherwise.
- Keeps processes that listen on a TCP port and run from a folder inside your home folder. Apps and system processes run from `/`, so Figma, OneDrive and Control Center stay hidden. "Show app and macOS servers", in Settings, brings them back. (The folder is the test, not the file path: Homebrew's Python runs from inside an app bundle.)
- Servers an agent starts count wherever they run in the home folder, `~/Library` included. Agents are the CLIs Copilot, Claude Code, Codex, Cursor's agent, Gemini, Aider, opencode, Goose and Amp, and the Claude app's `disclaimer` helper, which starts Claude Code and launch.json previews. Claude Code's CLI runs from inside a bundle (`…/claude.app/Contents/MacOS/claude`), so the agent check comes before the app check; otherwise a server it started directly, with no shell in between, read as the app's own and was hidden. Claude keeps scratch workspaces in `~/Library/Application Support/Claude/`. A launch.json preview saves the command the helper was given (`npm --prefix web run dev`), since npm rewrites its own title to `npm run dev`. An agent's own ports, like Claude Code's link to its IDE, aren't servers.
- Jobs aren't servers (Mac). A test run, build, lint or typecheck, judged by the last step of its command (`npm test | tail`, `npx vitest`, `next build`; in `npm run build && npm start` the last step is the server), and anything on a random port (49152 and up) in its first 10 minutes, like a script that serves a site to a browser it's driving. They show only under "Show app and macOS servers", get no history and no snapshot. After 10 minutes on a random port, it's a server. What Loco Loco started or already lists stays a server, so restarting an old entry on a random port works. Stopped entries that were jobs are dropped from history on launch. A script kept in a temp folder (`/tmp`, `/private/tmp`, `/var/folders`, so agent scratchpads too) is a job as well, like an agent's `python3 /tmp/crawl.py`: it serves a site for a moment and is deleted after, so it could never be restarted. A static server in a temp folder (`python3 -m http.server`) names no script and stays a server.
- Restart checks that the script a command names still exists, and says "Script not found: crawl.py" when it doesn't.
- One row per server. A port open on both IPv4 and IPv6 counts once. If a server listens on more than one port, the row shows the lowest and the context menu lists the rest.
- Name: the project folder (nearest folder with `package.json`, `pyproject.toml` or `.git`), skipping `dist`, `build`, `public`, `docs` and `out`. For `uv run name`, the name. If the folder isn't a project, the script's name (`auth-mock.py` → auth-mock).
- Start time is today's time ("10:37 AM") or the date ("Oct 7").

**Stopping**
- Sends a normal quit signal to the server, its child processes, and anything left in a process group one of them leads. If it's still running after 5 seconds, the row offers Force stop.
- No confirmation for one server, because Stopped can bring it back. Stop all… asks once, in a standard alert ("Stop all 10 servers?" with Stop all and Cancel).

**History and restart**
- Every server that stops is saved to Stopped, however it stopped: from the app, Ctrl+C in a terminal, or a crash. The app saves the folder, the command, the port and the PATH.
- The saved command is the one that starts the server. A one-line script counts only when, besides `cd`, exports and venv activation, it runs one command (`cd web && npm run dev`). An agent's script that edits files, checks ports or runs a harness (`sed -i … && lsof …; python3 shots.py`) would redo all of that, so the server's own command is saved instead: the top process that runs inside the project.
- A server saved before that rule, with a script, asks before Restart runs it. It offers the project's own dev command (`npm run dev`, `pnpm dev`, `yarn dev`) from its package.json, or, without one, shows the script and runs it only on a yes.
- Restart runs the same command in the same folder in the background, as a child of Loco Loco in its own session, and writes its output to `~/Library/Logs/Loco Loco/<name>.log`. From Nov 19 to 25, 2026 servers ran as launchd jobs, so macOS would count them apart from Loco Loco. It also checked each program by name for folders like Documents, so `uv` and `sh` were refused there ("Operation not permitted", exit codes 2 and 126). As a child, a server uses Loco Loco's own permission, and Activity Monitor counts it as Loco Loco. Jobs left from then are removed when they stop or on launch.
- Logs are cut to their last 2 MB each time their server starts.
- At most 2 servers start at once. The rest wait in Running, marked Queued, in order. Restart all in a project asks first when it would start more than 3.
- The brake: a server Loco Loco started in this session is stopped, with Force stop 3 seconds later if needed, once its processes pass 300 or their memory passes 6 GB. Its row says why: "Stopped: 2,979 processes in 3 min". Servers started elsewhere are left alone.
- History saves at most 64 processes of a running server, the ones nearest its root, and none for a stopped one. Saves wait up to 5 seconds to group changes, and happen at once on quit.
- Python servers run with `PYTHONUNBUFFERED=1`, so their log fills while they run instead of when they quit.
- The row shows a spinner until the port opens. If the process quits first, or 60 seconds pass, the row shows why ("Exited with code 1", "Port in use", "Timed out") and offers Show log and Restart.
- Restarted servers keep running when you quit Loco Loco.
- History keeps 20 servers ("Keep history" in Settings: 10, 20 or 50), saved in `~/Library/Application Support/Loco Loco/history.json`. Stopped shows the 5 latest. The rest sit under "More", collapsed, the way Notion's sidebar collapses its pages. More shows only when it hides 2 or more servers; with 6 stopped, all 6 show, because a More row would take the sixth row's place. More opens in place: the panel grows to the height of the screen, then scrolls. "Clear history…" asks once.
- Remove from history, in a stopped server's context menu or with ⌘⌫, forgets that one server without asking, so short-lived runs like test suites can go without clearing the rest. Its log stays, as with Clear history. With ⌘⌫ the highlight moves to the next stopped row, and never to a running one, so pressing it again can't stop a server.
- Open in Terminal opens a Terminal window in the server's folder. Open in Cursor opens the folder in Cursor, and only shows when Cursor is installed.
- Limit: a server started with extra environment variables (from an IDE run profile, say) may need them. Restart uses the folder, the command and PATH. If that fails, the log says why.

**Keyboard shortcut**
- ⌃⌥L, from any app, opens the panel in the middle of the screen with the pointer, clear of the menu bar and the Dock. Pressed again, it closes. While the panel is open its top edge stays put, so rows don't jump; it moves up only when the panel grows past the bottom. The menu bar icon isn't highlighted, since the panel doesn't hang from it.
- In Settings, click the shortcut field (or focus it and press Space) and type the keys. Delete means none, and Esc, Return or a click elsewhere stops recording. The current shortcut is off while recording, so pressing it records it again.
- A shortcut needs ⌃, ⌥ or ⌘ (F1 to F20 can stand alone), so it can't fire while you type. Keys that macOS already uses, such as ⌘Space for Spotlight, are refused with a pointer to System Settings under the field, which keeps recording. Other apps' shortcuts can't be seen, so a clash with one isn't caught.
- Uses Carbon's `RegisterEventHotKey`, which needs no Accessibility permission. Saved as `shortcut` in the app's defaults; an empty value means none.

**Settings**
- A standard grouped form in a small window, opened with ⌘, or Settings… in the ··· menu: Launch at login, Show count in menu bar, Show app and macOS servers, Group by project; Appearance and Transparent background; Keyboard shortcut; Keep history. Changes apply at once. ⌘W closes it and focus goes back to the app you were in.
- Appearance is System, Light or Dark, for the panel, the menus, the alerts and Settings. The menu bar icon follows the menu bar. Increase Contrast still applies.
- Transparent background puts the panel on Liquid Glass (the menu blur before macOS 26) instead of the solid surface. The glass is clipped to the panel's corners: its own faint shadow otherwise fills the window's corners, and macOS then draws a square shadow and outline around the panel.
- Saved as `appearance` and `transparent` in the app's defaults.

## Apple HIG, applied

- A menu bar extra. Its panel is a solid surface, after Notion and Linear, instead of the system material, unless Transparent background is on. The context menu and the ··· menu are real NSMenus, so they keep Liquid Glass, the accent highlight, checkmarks, ⌘Q and the submenu chevron.
- Panel: 360pt wide (320pt before project labels), 6pt padding, 28pt rows and headers, 8pt between the groups. Corners are concentric: 6pt rows inside a 12pt panel. Times, row buttons, Force stop and the ··· button all end 16pt from the panel's edge.
- Menus, as measured on this Mac (macOS 26): 5pt padding, 24pt rows, 11pt separators, 8pt highlight corners. The context menu is 158pt wide, the ··· menu 269pt.
- Text: SF Pro 13pt in rows, 12pt in headers (the group name semibold, the count regular). AppKit label colours. The secondary colour is a little darker than the system's so it passes 4.5:1 on white, and the failure reason uses the darker system red (#d70015, #ff453a in dark) for the same reason.
- Sentence case everywhere ("Open in browser", "Force stop", "Stop all…"). The HIG asks for title case in menus and buttons; this follows Notion and Linear.
- SF Symbols for everything except the octopus (see Brand): `stop.fill`, `arrow.clockwise`, `doc.text`, `trash`, `ellipsis`, `globe`, `link`, `folder`, `terminal`, `chevron.left.forwardslash.chevron.right` (Cursor), `checkmark`, `chevron.right`.
- One symbol and one name per action, in the rows and the context menu: `stop.fill` for Stop, `arrow.clockwise` for Restart (also on a server that didn't start), `doc.text` for Show log, `trash` for Remove from history (context menu only). Row buttons are plain glyphs that darken under the pointer, with a help tag. Stop is 11.75pt and the others 11pt, so the ink matches the mockup, and every row button is 21.5pt wide, so the icons line up from row to row.
- Keyboard: ⌃⌥L opens the panel from any app (it can be changed or turned off). In the panel, arrow keys move through rows, Return opens, ⌘⌫ stops a running server and removes a stopped one from history, ⌘R restarts, ⌘, opens Settings, ⌘Q quits, Esc or ⌘W closes, ⌘M puts a moved panel in the Dock.
- VoiceOver reads each row as "ops-validation-api, port 8000, running since 11:09 AM", with Stop and Restart as actions, and Remove from history on stopped rows.
- Light and dark come from the system unless Appearance in Settings picks one. Increase Contrast, Reduce Motion and accent colour come from the system.
- No Dock icon. Launch at login uses the system's login items, so it shows up in System Settings like any other app.

## Brand

An octopus, so the app feels friendly rather than technical. Direction: Deep sea, a white line octopus on navy (#16465A to #0D2B3B). The board is `docs/brand/octopus-directions.png`, made by `docs/brand/src`.

- Menu bar: a solid octopus as a 16pt template image, so macOS tints it like the other icons. When nothing is running, its eyes close and the count hides.
- Panel: when nothing is running, a small line octopus with closed eyes sits under "Nothing running" (34pt tall, 1.5pt line, tertiary colour).
- App icon: the line octopus on the navy squircle, with a heavier line at 32px and below. Alerts and Finder show it. macOS 26 keeps it as is, with no grey frame.
- One geometry for all three: `app/macos/Sources/LocoLoco/Octopus.swift`, a port of the board's generator.

## Build

- SwiftUI with AppKit where needed, Swift 6, built with Swift Package Manager (no Xcode needed on this Mac).
- The panel is a borderless panel window under a status item, hosting SwiftUI, so its surface, corners and shadow are ours. The two menus are NSMenus.
- Four parts: Scanner (finds servers), Store (history file), Runner (starts and stops, writes logs), UI (panel, context menu, ··· menu, Settings).
- Packaged as `Loco Loco.app`, signed locally, installed to `~/Applications`, added to login items.
- Two things found while measuring real menus on macOS 26: an item that uses the system's quit action gets an automatic xmark icon, so Quit uses its own action; and menu item badges draw a grey capsule, so the menus don't use them.
- No network access, no telemetry, no admin rights. It can only stop processes you own.

**Building and testing** (from `app/macos/`)
- `scripts/build.sh` builds the release app, signs it locally, quits the running copy, installs it to `~/Applications` and opens it. `--no-install` stops after the build. It redraws the app icon with `scripts/make-icon.swift` when that file or `Octopus.swift` changes.
- `scripts/test.sh` runs the LocoCore tests. With only the Command Line Tools, it points SwiftPM at their Testing framework.
- `swift run loco-scan` prints the servers the app would list, from the same scanner, with each server's project. `swift run loco-scan project <folder>…` prints the project folder for any folder.
- `scripts/build.sh --test-hooks` adds `TestHooks.swift`, which lets `build/loco-test` open the panel, hover, click and dump its state for screenshots. Don't keep that build installed.
- Folder access: the first time Loco Loco restarts a server from Documents, Desktop or Downloads, macOS asks once. Click Allow. The restart waits for the answer, up to the 60 second limit. The app is signed locally, so macOS treats each rebuild as a new app and asks again.

**Checked already.** A test program built with only the Command Line Tools found all 12 servers running now (the mockups show the 10 from when I drew them). For each one it read the port, the folder and the command, using the same system calls the app will use. The flag that lets restarted servers outlive the app is available too. Paths are kept exactly as they are, even a folder name that ends in a space.

## How it was checked

Test servers ran from `/tmp/loco-site`, and a `--test-hooks` build drove the panel and took screenshots (Oct 9).

1. Start `python3 -m http.server 8765` in a test folder. It appears within 2 seconds with the folder's name. Passed.
2. Stop it from the panel. The port closes, the row moves to Stopped, the count drops. Passed.
3. Restart it. It's back on 8765 and the log file has its output. Passed, after adding `PYTHONUNBUFFERED`.
4. Stop a server outside the app. It shows up in Stopped. Passed, with `kill` from a shell.
5. Restart a command that fails. The reason shows, and Show log opens the log. Passed.
6. Open in Terminal and Open in Cursor open the server's folder. Not run, so no windows opened while you worked.
7. Quit Loco Loco. The servers it restarted keep running. Passed: a server restarted by one build kept running through the next install.
8. Compare with `lsof` on the servers running now. Passed: the same 9 dev ports, with Figma, Control Center, OneDrive, rapportd and GitHub hidden.
9. Light and dark, VoiceOver, keyboard only. Light, dark and keyboard passed. VoiceOver not run.

Also checked: Force stop after 5 seconds, Stop all… and Clear history… (both answered Cancel), focus going back to the previous app after an alert, More with 6 and 7 stopped, the empty state, and frames 2 to 15 side by side with the app.

Projects (Oct 14), checked the same way with test servers in a fake home folder, one process per server: labels in light and dark, labels holding still under hover, Stopped rows, grouping in light and dark with the right panel height, the grey Other group, Rename project… (typed name, tint kept, restart lands back in the renamed group), two folders renamed into one group and back, arrow keys skipping headers, and `loco-scan project` against the real Documents folder (worktrees, nested repos and loose folders). 19 unit tests pass.

Fixed on the way: in a full-screen space the menu bar hides once the pointer leaves it, and the open panel used to follow it up by about 62pt, off the top of the screen. The panel now keeps the top it opened at, and never sits higher than a menu bar below the top of the screen. Checked in a normal space (no change in position); the full-screen case was not run, so no space was taken over while he worked.

Remove from history, checked on Oct 13 with `python3 -m http.server` test servers and a `--test-hooks` build: from the context menu, the row leaves Stopped and `history.json`; with ⌘⌫, the highlight moves to the next stopped row, clears when none are left, and a further ⌘⌫ leaves the running server alone; ⌘⌫ on a running row still stops it.

The keyboard shortcut, checked on Oct 13 the same way: the panel opens centred on the pointer's screen to the point, without the menu bar highlight; the recorder alert takes focus, shows held modifiers, records ⌃⌥⇧K and saves it with Return, and the ··· menu then shows it; Delete sets none, Esc and Return reach Cancel and Save, an F-key alone records; ⌘Space and ⇧⌘3 read as taken by macOS and ⌃⌥L doesn't; a hot key event reaches the handler. Not run: pressing the real keys from another app, so no keystrokes went to the apps you were using.

The octopus, checked the same way: the menu bar glyph awake and asleep (3pt to the count, as on the board), the empty state in light and dark with and without history, row icon sizes against the mockup, both alerts with the new icon, and the Finder icon on macOS 26.

Previews, needs and project lines, checked on Nov 2 with a `--test-hooks` build pointed at a copy of history (`LOCO_HISTORY`) and three demo servers in a temp folder (web → api → mock, the API started by a script with a CORS list): needs found for every real server and the demo; the card on a running page, an API's `/docs`, a stopped deck read from its folder, and in dark; restart in order (mock starting, api and web Queued, all up in 1.5 seconds); the API's script removed, so it exits with 127 and web says "Needs 18002" while mock keeps running; the demo page's POST never reached its server; project Stop on hover (not clicked) and both help tags; the Needs submenu for 3102 (8002 ticked, the rest of the project below); the Settings switch. 43 unit tests pass. Not run: Restart all on a project, and the right-click menu's picture (its items were read instead).

Jobs, checked on Nov 3 with a `--test-hooks` build on a copy of the real history: 40 stopped rows went (57 to 17 entries, Stopped from 51 to 11), the 6 running servers stayed; a script on a random port stayed out of Running and history and showed under "Show app and macOS servers"; an old entry on a random port restarted and stayed up through 20 seconds of scans. One restart failed with "Address already in use" on a port that nothing was accepting on, most likely another app's outgoing connection. That can happen to any fixed choice in the random range. 49 unit tests pass.

Hosted links, checked on Nov 3 with a `--test-hooks` build on copies of the data and three real projects in a temp home folder: found, grouped and saved with no keys in `links.json`; the card with a styled Next.js snapshot from its build folder; Copy to the clipboard with the check; project Copy as HTML and plain text; a server's card with its Hosted line. A walk of the real Documents found 12 deployments and 10 unique links in 4.3 seconds. 55 unit tests pass. Not run: Add link and Rename… alerts, the right-click menu's picture, and a real deploy being picked up.

Pages and projects, checked on Dec 24 with a `--test-hooks` build: the real history from a copy, every screen in light and dark beside the board; then a made-up home folder with two taken ports, a crash, a slow page and a deleted folder. Copies of a small launcher named after Antigravity, Codex, Claude, GitHub Copilot and Cursor started servers with no shell, and all five were found, while the same thing under a music app was not. The real Copilot answered a question about the made-up pages in 6 seconds. Arrow keys, Return, Esc, and Stop from the right-click menu passed. Not run: a server started by the real Antigravity, a question about the real history, and VoiceOver.

## Open questions

None.
