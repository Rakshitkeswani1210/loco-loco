# Product

<!-- impeccable:product-schema 1 -->

## Platform

ios

(Closest bare value. The product is a native macOS 26 Tahoe menu bar app, where Apple HIG for macOS governs, and a native Windows 11 notification-area app, where the Windows 11 and Fluent guidelines govern.)

## Stack

Swift 6 + SwiftUI hosted in a borderless panel under an `NSStatusItem` (so the panel's surface is ours), AppKit `NSMenu` for the context and ··· menus, libproc/sysctl for process data. Built with SwiftPM from Command Line Tools (no Xcode on this Mac), bundled as `Loco Loco.app`, ad-hoc signed.

Windows: C# on .NET 10 + WinUI 3 (Windows App SDK) in a borderless flyout above the notification-area icon (H.NotifyIcon), WinUI `MenuFlyout` for the menus, the IP Helper API and process reads for process data. Unpackaged and self-contained, shipped as x64 and Arm64 zips on GitHub releases, unsigned. No code is shared with the Mac app; both follow the same rules (`docs/PLAN.md`, `docs/WINDOWS.md`).

## Users

Rakshit, a designer-engineer who runs many local dev servers at once (Next.js, Vite, uv/Python APIs, static deck servers), mostly started from Cursor terminals and Copilot CLI sessions, across several projects and git worktrees.

## Product Purpose

Loco Loco is a menu bar extra that shows every local dev server that is running, stops any of them in one click, and keeps a history so a stopped server restarts with the same command in the same folder. Success: he never opens a terminal or `lsof` to find, free, or bring back a port.

## Positioning

It records how each server was started (folder + command), so Restart works even for servers it did not launch, including ones stopped with Ctrl+C elsewhere.

## Operating Context

- 10+ listeners at a time; ports collide (3000 is used by two projects).
- Servers are often launched by agents through `bash -c 'cd … && …'` wrappers, so the listening process is several levels below the command a person would re-run.
- Wrappers rewrite their titles (`pnpm dev`, `next-server (v16.3.3)`, `npm exec vite preview …`).
- Other apps also listen on ports (Figma, OneDrive, GitHub Copilot, AirPlay); these are not dev servers.

## Capabilities and Constraints

- Shows dev servers only by default; "Show app and macOS servers" in Settings includes the rest (on Windows, "Show app and Windows servers" in the ··· menu).
- Stop is one click (graceful, then Force stop if needed), with no question, because a page can be started again. Stopping many at once asks first, and so does anything that can't be undone.
- Restart runs in the background; output goes to a log he can open from the app.
- Safe by default (Mac): Restart only reruns a command that starts the server, never an agent's script that edits files or starts other apps. It starts 2 servers at a time, and stops a server it started that runs away (over 300 processes or 6 GB).
- History is local only; stores folder, command and PATH, never other environment variables.
- Menu bar only (no Dock icon), launch at login. On Windows: notification area only (no taskbar button), Start with Windows, and a right-click menu on the icon.
- Can only see and stop processes owned by the current user.
- On the Mac, settings live in a small Settings window (⌘, or Settings… in the ··· menu), including Appearance (System, Light or Dark) and a Transparent background switch. On Windows they live in the ··· menu.
- Mac: projects on the left, their pages on the right, one size in every state (752 × 534). A page is a picture, its name and its project: no port numbers. "Rename project…" is in the right-click menus. Worktrees follow their main repo, and a Clover board belongs to the project it shows. Not yet on Windows.
- Mac: the place's name is a heading, with Start all and Stop all beside it. Point at a page for Stop, or for Copy link on a hosted one. Start all never opens browser tabs.
- Mac: the panel hangs from the octopus until it's dragged by its top bar. Then it's a window: it stays open, remembers its place, and has a window's close and minimize buttons.
- Mac: a click opens a page. A stopped one starts what it needs, then itself, on a free port when its own is taken, and opens once it has loaded. Pictures are read-only page loads, kept in Caches. Not yet on Windows.
- Mac: search across every page and hosted link, by name, project, folder, command and page title. Browse first, search second, GitHub Copilot last: it gets the question and the names, projects and dates of pages, has no tools, can only answer with pages from the list, and asks before its first use.
- Mac: test runs, builds and anything young on a random port count as jobs, not servers: no row, no history, no snapshot, unless "Show app and macOS servers" is on.
- Mac: a Hosted tab lists Rayfin demos, read from local deploy files, to open, copy and share. No sign-in and no network calls.
- Decided: name Loco Loco; count next to the icon (can be turned off); Stop all… with one confirmation; 20 servers of history (10, 20 or 50) on Windows, 30 days on the Mac (7, 30 or 90), because a count ran out in days; Open in Terminal and Open in Cursor; ⌃⌥L opens the panel in the middle of the screen from any app (can be changed or turned off).

## Brand Commitments

Apple HIG for behaviour: system font, SF Symbols for actions, Light and Dark appearance, real NSMenus with the system glass and accent highlight. The look of the panel follows Notion and Linear (researched on Mobbin): a solid surface, groups with a count in the header, quiet 28pt rows, sentence case. On Windows the same flyout uses Segoe UI Variable, Segoe Fluent Icons, WinUI menus and dialogs, and 32 px rows.

Identity: an octopus, so it feels friendly rather than technical. Deep sea: a white line octopus on navy (#16465A to #0D2B3B) for the app icon, a solid octopus in the menu bar (or the notification area, with an accent count badge) that closes its eyes when nothing runs, a soft blue octopus on the Mac's empty screens, and a small sleeping line octopus in the empty Windows panel.

## Evidence on Hand

Real servers running on 2026-10-09 (ports 3000, 3001, 4193, 4211, 4322, 4323, 8000, 8090, 8103, 8741) and their launch chains; project registry at `~/.copilot/skills/run-on-localhost/references/projects.md`.

## Product Principles

- The page and its project are the content; the port is plumbing (on Windows, the port still leads).
- One click for the common action, a menu for the rest.
- Never lose how a server was started.
- Never stop something that is not a dev server without being asked.

## Accessibility & Inclusion

VoiceOver (Narrator on Windows) labels for every row and action, full keyboard navigation in the panel, Reduce Motion and Increase Contrast (animation off and contrast themes on Windows) respected.
