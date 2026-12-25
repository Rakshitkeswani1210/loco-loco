import Foundation
import Testing
@testable import LocoCore

/// Commands Restart may run again, process lists, logs and Spotlight lines.
@Suite struct CleanCommandTests {
  @Test func aServerCommandIsClean() {
    #expect(Naming.isCleanCommand("npm run dev"))
    #expect(Naming.isCleanCommand(#"cd "/Users/me/Documents/Acme /web" && npm run dev > /tmp/web.log 2>&1"#))
    #expect(Naming.isCleanCommand("cd api && source .venv/bin/activate && PORT=8002 exec uvicorn main:app --reload"))
    #expect(Naming.isCleanCommand("export NODE_ENV=development; pnpm dev"))
    #expect(Naming.isCleanCommand("python3 -m http.server 8852 --bind 127.0.0.1"))
  }

  @Test func anAgentScriptIsNot() {
    // An agent's screenshot run: edit a file, check a port, then a harness that starts other servers.
    let shots = #"cd ~/.agent/session/files/demos/_src && sed -i '' 's/  except ProcessLookupError: pass/  except (ProcessLookupError, PermissionError): pass/' cap_apps.py && lsof -nP -iTCP:3490 -sTCP:LISTEN -t; cd /tmp && python3 ~/.agent/session/files/demos/_src/cap_apps.py web docs admin"#
    #expect(!Naming.isCleanCommand(shots))
    #expect(!Naming.isCleanCommand("cd web && sed -i '' 's/a/b/' app.py && grep -n admin app.py && cd /tmp && timeout 300 python3 shots.py"))
    #expect(!Naming.isCleanCommand("npm install && npm run dev"))
    #expect(!Naming.isCleanCommand("npm run dev | tee dev.log"))
    #expect(!Naming.isCleanCommand("lsof -ti :3000 | xargs kill; npm run dev"))
    #expect(!Naming.isCleanCommand("sleep 2"))
    #expect(!Naming.isCleanCommand("cd web\nnpm run dev"))
    #expect(!Naming.isCleanCommand(""))
  }

  @Test func separatorsInsideQuotesDontSplit() {
    #expect(Naming.steps(#"echo "a && b"; ls"#) == [#"echo "a && b""#, "ls"])
    #expect(Naming.steps("npm run dev > out.log 2>&1 &") == ["npm run dev > out.log 2>&1"])
    #expect(Naming.steps(#"cd x && sed -i '' 's/a;b/c/' f"#) == ["cd x", #"sed -i '' 's/a;b/c/' f"#])
  }

  @Test func theDevCommandFollowsTheLockfile() {
    let pkg = Data(#"{"scripts":{"dev":"next dev -p 3410","build":"next build"}}"#.utf8)
    func files(_ names: [String: Data]) -> (String) -> Data? { { names[($0 as NSString).lastPathComponent] } }
    #expect(Naming.suggestedCommand(dir: "/p", read: files(["package.json": pkg])) == "npm run dev")
    #expect(Naming.suggestedCommand(dir: "/p", read: files(["package.json": pkg, "pnpm-lock.yaml": Data()])) == "pnpm dev")
    #expect(Naming.suggestedCommand(dir: "/p", read: files(["package.json": pkg, "yarn.lock": Data()])) == "yarn dev")
    let start = Data(#"{"scripts":{"start":"node server.js"}}"#.utf8)
    #expect(Naming.suggestedCommand(dir: "/p", read: files(["package.json": start])) == "npm start")
    #expect(Naming.suggestedCommand(dir: "/p", read: files(["package.json": Data("{}".utf8)])) == nil)
    #expect(Naming.suggestedCommand(dir: "/p", read: files([:])) == nil)
  }
}

@Suite struct ProcessListTests {
  private func ref(_ pid: Int32) -> ProcRef { ProcRef(pid: pid, startMicros: UInt64(pid) * 1000) }

  @Test func aHugeTreeSavesOnlyTheProcessesNearItsRoot() throws {
    let t0 = Date(timeIntervalSince1970: 1_800_000_000)
    let procs = (100..<3100).map(ref)
    let s = Server(
      root: ref(100), startedAt: t0, ports: [3410], name: "web", projectDir: "/Users/me/web", command: "npm run dev",
      commandDir: "/Users/me/web", path: nil, isDevServer: true, processes: procs, executable: nil)
    var h = History()
    let id = try #require(h.reconcile([s], now: t0).links[s.root])
    #expect(h[id]?.procs?.count == History.procLimit)
    #expect(h[id]?.procs?.first == ref(100))
  }

  @Test func aStoppedServerSavesNoProcesses() throws {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("loco-history-\(UUID().uuidString).json")
    defer { try? FileManager.default.removeItem(at: url) }
    let t0 = Date(timeIntervalSince1970: 1_800_000_000)
    let s = Server(
      root: ref(100), startedAt: t0, ports: [3410], name: "web", projectDir: "/Users/me/web", command: "npm run dev",
      commandDir: "/Users/me/web", path: nil, isDevServer: true, processes: (100..<200).map(ref), executable: nil)
    var h = History()
    h.reconcile([s], now: t0)
    h.reconcile([], now: t0 + 10)
    try h.save(to: url)
    let loaded = History.load(from: url)
    #expect(loaded.count == 1)
    #expect(loaded[0].procs == nil)
  }
}

@Suite struct LogTests {
  @Test func aLongLogKeepsItsEndFromALineStart() throws {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("loco-log-\(UUID().uuidString).log")
    defer { try? FileManager.default.removeItem(at: url) }
    let lines = (0..<1000).map { "line \($0)" }.joined(separator: "\n") + "\n"
    try Data(lines.utf8).write(to: url)
    Launcher.trim(url, to: 100)
    let text = try String(contentsOf: url, encoding: .utf8)
    #expect(text.hasPrefix("[Loco Loco] Older output trimmed.\nline "))
    #expect(text.hasSuffix("line 999\n"))
    #expect(text.utf8.count < 140)
  }

  @Test func aShortLogIsLeftAlone() throws {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("loco-log-\(UUID().uuidString).log")
    defer { try? FileManager.default.removeItem(at: url) }
    try Data("one\ntwo\n".utf8).write(to: url)
    Launcher.trim(url, to: 100)
    #expect(try String(contentsOf: url, encoding: .utf8) == "one\ntwo\n")
  }
}

@Suite struct SpotlightTests {
  @Test func projectsComeFromRayfinFoldersOutsidePackages() {
    let out = """
      /Users/me/Documents/Acme /cowork-kit/hosted/rayfin/rayfin.yml
      /Users/me/Documents/Widgets/hosted/rayfin/rayfin.yml
      /Users/me/Documents/Deck/node_modules/@acme/cli/templates/blank-app/rayfin/rayfin.yml
      /Users/me/Documents/Site/.next/server/rayfin/rayfin.yml
      /Users/me/Documents/Notes/rayfin.yml
      """
    #expect(Hosted.projects(fromSpotlight: out) == ["/Users/me/Documents/Acme /cowork-kit/hosted", "/Users/me/Documents/Widgets/hosted"])
  }
}

@Suite struct StartDirTests {
  let app = "/Users/me/Documents/Acme/ts/apps/design-system"

  @Test func aRelativeCdTheShellAlreadyRanIsUndone() {
    #expect(Naming.startDir(command: "cd ts/apps/design-system && pnpm start", cwd: app) == "/Users/me/Documents/Acme")
    #expect(Naming.startDir(command: #"cd "./ts/apps/design-system/" && pnpm start"#, cwd: app) == "/Users/me/Documents/Acme")
    #expect(Naming.startDir(command: "cd ts && cd apps/design-system && node proxy.mjs 5191", cwd: app) == "/Users/me/Documents/Acme")
  }

  @Test func otherCommandsKeepTheFolder() {
    #expect(Naming.startDir(command: "pnpm start", cwd: app) == app)
    #expect(Naming.startDir(command: "cd /Users/me/Documents/Acme/ts/apps/design-system && pnpm start", cwd: app) == app)
    #expect(Naming.startDir(command: "cd ~/Documents/Acme/ts/apps/design-system && pnpm start", cwd: app) == app)
    #expect(Naming.startDir(command: "cd ../web && pnpm start", cwd: app) == app)
    // Already run from the folder above: the folder doesn't end with the cd, so it stays.
    #expect(Naming.startDir(command: "cd ts/apps/design-system && pnpm start", cwd: "/Users/me/Documents/Acme") == "/Users/me/Documents/Acme")
    #expect(Naming.startDir(command: "cd design-system && pnpm start", cwd: "/design-system") == "/design-system")
  }
}

@Suite struct TempScriptTests {
  let proj = "/Users/me/Documents/Acme/web"

  @Test func theScriptFileIsFoundInTheCommand() {
    #expect(Naming.scriptPath(command: "python3 /tmp/crawl.py", cwd: proj) == "/tmp/crawl.py")
    #expect(Naming.scriptPath(command: "python3 -u scripts/serve.py --port 3611", cwd: proj) == proj + "/scripts/serve.py")
    #expect(Naming.scriptPath(command: "cd tools && node proxy.mjs 5191", cwd: proj) == proj + "/tools/proxy.mjs")
    #expect(Naming.scriptPath(command: "PORT=4000 exec node /private/tmp/run/server.js", cwd: proj) == "/private/tmp/run/server.js")
    #expect(Naming.scriptPath(command: "./serve.sh", cwd: proj) == proj + "/serve.sh")
  }

  @Test func commandsWithoutAFileHaveNone() {
    #expect(Naming.scriptPath(command: "python3 -m http.server 3601 -d out", cwd: proj) == nil)
    #expect(Naming.scriptPath(command: "npm run dev", cwd: proj) == nil)
    #expect(Naming.scriptPath(command: "npx next dev -p 3610", cwd: proj) == nil)
    #expect(Naming.scriptPath(command: "node -e 'require(\"http\").createServer().listen(3000)'", cwd: proj) == nil)
  }

  @Test func aScriptInATempFolderIsAJob() {
    #expect(Naming.isTask(command: "python3 /tmp/crawl.py", ports: [3611], age: 3000, cwd: proj))
    #expect(Naming.isTask(command: "python3 serve.py", ports: [8000], age: 3000, cwd: "/private/tmp/agent/scratchpad"))
    #expect(Naming.isTask(command: "node /var/folders/xy/T/shot.mjs", ports: [4000], age: 3000, cwd: proj))
    // A static server in a temp folder names no script, so it stays a server.
    #expect(!Naming.isTask(command: "python3 -m http.server 8852", ports: [8852], age: 3000, cwd: "/private/tmp/agent/scratchpad"))
    #expect(!Naming.isTask(command: "python3 scripts/serve.py", ports: [3611], age: 3000, cwd: proj))
    #expect(!Naming.isTask(command: "python3 /tmp/crawl.py", ports: [3611], age: 3000))
  }
}

@Suite struct AgentTests {
  @Test func claudeCodeIsAnAgentEvenInsideABundle() {
    let cli = "/Users/me/Library/Application Support/Claude/claude-code/2.1.331/5cdc5c10ac5c/claude.app/Contents/MacOS/claude"
    #expect(Naming.isHost(names: [cli]))
    #expect(Naming.isAppExecutable(cli))  // Why the agent check has to come first.
    #expect(!Naming.isHost(names: ["/Applications/Claude.app/Contents/MacOS/Claude"]))
  }

  @Test func theClaudeAppsLauncherIsKnown() {
    #expect(Naming.isAgentLauncher("/Applications/Claude.app/Contents/Helpers/disclaimer"))
    #expect(!Naming.isAgentLauncher("/usr/local/bin/disclaimer"))
    #expect(!Naming.isAgentLauncher("/Applications/Claude.app/Contents/MacOS/Claude"))
  }

  @Test func anyCopyOfLocoLocoIsUs() {
    #expect(Naming.isLocoLoco("/Users/me/Applications/Loco Loco.app/Contents/MacOS/LocoLoco"))
    #expect(Naming.isLocoLoco("/Users/me/Documents/Localhost/app/macos/build/Loco Loco.app/Contents/MacOS/LocoLoco"))
    #expect(!Naming.isLocoLoco("/opt/homebrew/bin/node"))
  }
}
