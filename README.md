<img src="docs/brand/app-icon.png" width="96" alt="Loco Loco app icon">

# Loco Loco

An app for the localhost servers you have running, in the macOS menu bar or the Windows taskbar. See them in one place, stop the ones you don't need, and restart them later from Stopped.

## Install on a Mac

You need macOS 14 or later and the Xcode Command Line Tools. If `swift --version` prints nothing, run `xcode-select --install` first.

```sh
git clone https://github.com/Rakshitkeswani1210/loco-loco.git
cd loco-loco/app/macos
./scripts/build.sh
```

The script builds the app, puts it in `~/Applications` and opens it. An octopus shows up in the menu bar, with the number of running servers next to it. When nothing is running, the octopus sleeps.

macOS may ask to let Loco Loco access a folder such as Documents or Desktop. Click Allow, so it can name each server after its project folder.

To update, run `git pull` and the script again.

## Install on Windows

You need Windows 11.

1. Download `LocoLoco-1.0.0-windows-x64.zip` from [Releases](https://github.com/Rakshitkeswani1210/loco-loco/releases/latest). On an Arm PC, take the `arm64` zip.
2. Unzip it anywhere, for example into `Documents`, and run `Loco Loco.exe` in the `Loco Loco` folder.
3. The app isn't signed, so SmartScreen asks the first time. Click More info, then Run anyway.
4. The octopus starts under ^ at the right of the taskbar. Drag it onto the taskbar so it's always in view.

To update, quit Loco Loco and unzip the new version over the old folder.

## Use

- Click the octopus. On the Mac, your projects are on the left and their pages are on the right, each with a picture. It opens on Open now. On Windows you see Running and Stopped.
- Or press ⌃⌥L in any app to open Loco Loco in the middle of the screen. Press it again, or Esc, to close. To change it or turn it off, open Settings.
- Click a page to open it in the browser. On the Mac, a stopped page starts first and opens once it has loaded. If its port is taken, it runs on a free one. On Windows, hover a running row to stop it.
- On the Mac, point at an open page and press Stop on its picture. It stops at once, and a click starts it again. Right-click a page to restart it, copy its link, open its folder or see its log. On Windows, hover a stopped row to restart it. Either way it runs the same command in the same folder, in the background.
- Right-click a row for Copy URL, Show in Finder (File Explorer on Windows), Open in Terminal, Show log, and Open in Cursor if you have Cursor.
- To forget a stopped server, right-click it and choose Remove from history, or select it with the arrow keys and press ⌘⌫. The Mac asks first, because it can't be undone. Clear history… in the ··· menu forgets them all.
- On the Mac, each row shows its project in a coloured label. The project is the first folder in Documents, Desktop or Downloads (or in your home folder), and a git worktree shows the project of its main repo. Right-click a row and choose Rename project… to give it a shorter name.
- On the Mac, the same page from another port or a copy of its folder shows once. Test runs, services and pages whose folder is gone stay out of the way, and search still finds them.
- On the Mac, Restart starts what a server needs first, one at a time: a frontend's API, then the frontend. Loco Loco finds them in the start command, its script, its .env files and its environment. Right-click › Needs fixes a wrong guess.
- On the Mac, the buttons beside a project's name start or stop all its pages. Stop all asks first, and so does Start all with more than 6 pages. Pages start 2 at a time, without opening in the browser. Open now has Stop all for everything. Right-click a project to rename it.
- On the Mac, drag the empty part of the top bar to move the window. It then stays open while you use other windows, and opens in the same place next time. It gets a Mac window's buttons at the top left: red closes it (or ⌘W, or Esc) and yellow puts it in the Dock (or ⌘M). Your pages keep running either way, and the octopus or the shortcut brings it back. Double-click the top bar to send it back under the octopus.
- On the Mac, Restart reruns only the command that starts a server. If a server was saved with a script that does more, like an agent's script that edits files, Loco Loco asks first and offers the project's `npm run dev`. A server it started that passes 300 processes or 6 GB of memory is stopped, and its row says why.
- On the Mac, the Hosted tab lists your Rayfin demos, found from each project's `rayfin` folder under Documents. Click one to open it, or point at it and press Copy link. Right-click for Copy name and link, which pastes as a hyperlink in Teams and Outlook, Open in Fabric, Rename… and Hide. Add link… in the ··· menu takes any other link.
- On the Mac, type as soon as the panel is open, or click the search button, to find any page or hosted link by name, project, folder, command or title. Return opens the first result, and Esc goes back. If no words match, Ask Copilot can look for you. It needs the GitHub Copilot command (`copilot`), signed in.
- On the Mac, the ··· menu has Stop all…, Clear history…, Add link…, Settings… (⌘,) and Quit.
- Settings has Launch at login, the menu bar count, which servers to show, page pictures, Appearance (System, Light or Dark), Transparent background (Liquid Glass), the keyboard shortcut and how long to keep history (7, 30 or 90 days on the Mac).
- On Windows, the ··· menu has Stop all, Start with Windows and the other settings, and right-clicking the octopus gives Open Loco Loco, Stop all… and Quit Loco Loco.

Loco Loco lists processes that listen on a port and run from a folder inside your home folder, so apps like Figma stay hidden. On the Mac, jobs that open a port for a moment stay hidden too: test runs, builds, and anything on a random high port for its first 10 minutes. It can only see and stop your own processes.

## Your data

Everything stays on your computer, unless you use Ask Copilot on the Mac. That sends GitHub Copilot your question and the names, projects and dates of up to 200 pages. It asks before the first time, and never sends pictures, commands, folders or addresses. For each stopped server, the history keeps the folder, command, port and PATH, and no other environment variables. On the Mac it also keeps the page's title and the ports a server needs (ports only, never the values they came from). The Hosted tab reads only the URL, date and Fabric link from Rayfin's deploy file and the name and ports from `rayfin.yml`. It never reads your Rayfin sign-in or `.env`, and makes no network calls to do it.

- Mac history: `~/Library/Application Support/Loco Loco/history.json`. Restart output: `~/Library/Logs/Loco Loco/`. Hosted links: `links.json` in the same folder as the history. Page snapshots: `~/Library/Caches/Loco Loco/Snapshots/`
- Windows history: `%LOCALAPPDATA%\Loco Loco\history.json`. Restart output: `%LOCALAPPDATA%\Loco Loco\Logs\`

## Uninstall

- Mac: choose Quit Loco Loco from the ··· menu, then delete `~/Applications/Loco Loco.app` and the three folders above.
- Windows: turn off Start with Windows in the ··· menu, choose Quit Loco Loco, then delete the `Loco Loco` folder you unzipped and `%LOCALAPPDATA%\Loco Loco`.

## Develop

- `app/macos/scripts/test.sh` runs the Mac tests.
- `app/windows` is the Windows app, in C# with WinUI 3. You need the .NET 10 SDK. On Windows, `scripts/test.ps1` runs the tests, `scripts/build.ps1` builds both zips into `app/windows/dist`, and `scripts/check.ps1` runs the app on demo servers and takes screenshots. GitHub Actions runs all three on every push.
- `docs/PLAN.md` has the Mac decisions and how the app was checked, and `docs/WINDOWS.md` the same for Windows. `PRODUCT.md` is the product brief.
- `docs/flow/` has the flow images (`docs/flow/windows/` for Windows), and `docs/brand/` the octopus.
- The HTML mockups in `mockups/` use SF Symbols, which aren't in the repo. To export them from your Mac, run this from the repo root:

  ```sh
  mkdir -p mockups/symbols
  swift mockups/tools/export-symbols.swift mockups/symbols $(cat mockups/tools/symbols.txt)
  ```

  The macOS wallpapers behind the mockups aren't included either, so you'll see plain blue instead.

## License

MIT. See [LICENSE](LICENSE).
