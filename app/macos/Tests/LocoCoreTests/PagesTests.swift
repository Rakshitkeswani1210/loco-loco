import Foundation
import Testing
@testable import LocoCore

private func entry(
  _ title: String?, name: String = "web", dir: String = "/Users/me/Documents/Acme", root: String? = "/Users/me/Documents/Acme",
  command: String = "npm run dev", port: UInt16 = 3000, seen: TimeInterval = 0, picture: Bool = true
) -> HistoryEntry {
  let start = ProcRef(pid: 10, startMicros: 1)
  let s = Server(
    root: start, startedAt: Date(timeIntervalSince1970: seen), ports: [port], name: name, projectDir: dir, command: command,
    commandDir: dir, path: nil, isDevServer: true, processes: [start], executable: nil)
  var e = HistoryEntry(server: s, now: Date(timeIntervalSince1970: seen))
  e.title = title
  e.projectRoot = root
  if picture { e.snapshotAt = Date(timeIntervalSince1970: seen) }
  return e
}

private func pages(_ entries: [HistoryEntry], open: Set<UUID> = [], gone: Set<String> = []) -> [Pages.Page] {
  Pages.build(entries, open: open, projectName: { Naming.baseName($0) }, exists: { !gone.contains($0) })
}

@Suite struct PageTitleTests {
  private func title(_ t: String?, name: String = "web", dir: String = "/w/Acme", command: String = "npm run dev", project: String? = "Acme") -> String {
    Pages.title(of: entry(t, name: name, dir: dir, command: command), project: project)
  }

  @Test func aToolsNameIsLeftOut() {
    #expect(title("Flow and problems – Localhost – Clover") == "Flow and problems")
    #expect(title("Untitled – Localhost – Clover") == "Untitled board")
    #expect(title("Orders API - Swagger UI") == "Orders API")
    #expect(title("Store 7316, ready for Friday — Store 7316 · District visit") == "Store 7316, ready for Friday")
    #expect(title("Dashboard — Acme") == "Dashboard — Acme")
  }

  @Test func plansAreNamedAfterTheirProject() {
    #expect(title("feature-x · plans") == "Acme plans")
    #expect(title("Directory listing for /", command: "python3 serve.py --root plans --port 8767") == "Acme plans")
    #expect(title("feature-x · plans", project: nil) == "Plans")
  }

  @Test func aTitleThatSaysNothingGivesWayToTheName() {
    #expect(title("Directory listing for /", name: "vote") == "vote")
    #expect(title("Vite + React", name: "orbit") == "orbit")
    #expect(title(nil, name: "serve") == "Acme")
    #expect(title(nil, name: "serve", project: nil) == "serve")
  }
}

@Suite struct PageListTests {
  @Test func theSamePageOnAnotherPortOrInACopyIsOnePage() {
    let old = entry("Home base", port: 3000, seen: 1), new = entry("Home base", dir: "/Users/me/Documents/Acme/.worktrees/b", port: 3001, seen: 2)
    let list = pages([old, new])
    #expect(list.count == 1)
    #expect(list.first?.main == new.id)
    #expect(list.first?.copies == [old.id])
  }

  @Test func theOpenCopyIsTheOneYouGet() {
    let old = entry("Home base", seen: 1), new = entry("Home base", port: 3001, seen: 2)
    #expect(pages([old, new], open: [old.id]).first?.main == old.id)
  }

  @Test func twoOpenCopiesAreBothThere() {
    let a = entry("Home base", seen: 1), b = entry("Home base", port: 3001, seen: 2), c = entry("Home base", port: 3002, seen: 3)
    let list = pages([a, b, c], open: [a.id, b.id])
    #expect(list.map(\.main) == [b.id, a.id])
    #expect(list.flatMap(\.copies) == [c.id])
  }

  @Test func sameTitleInAnotherProjectIsAnotherPage() {
    #expect(pages([entry("Home base"), entry("Home base", dir: "/w/Beta", root: "/w/Beta")]).count == 2)
  }

  @Test func jobsServicesAndDeletedFoldersStayOutOfTheWay() {
    let job = entry("Report", command: "npx remotion run render-main"), api = entry("JSON API", dir: "/w/api", root: "/w/api")
    let gone = entry("Old", dir: "/w/old", root: "/w/old"), page = entry("Shop", dir: "/w/shop", root: "/w/shop")
    let list = pages([job, api, gone, page], gone: ["/w/old"])
    #expect(list.filter { !$0.hidden }.map(\.title) == ["Shop"])
    #expect(pages([api], open: [api.id]).first?.hidden == false)
  }

  @Test func aHiddenCopyNeverHidesAPage() {
    let gone = entry("Shop", dir: "/w/old", seen: 9), page = entry("Shop", dir: "/w/shop", seen: 1)
    let list = pages([gone, page], gone: ["/w/old"])
    #expect(list.first { !$0.hidden }?.main == page.id)
  }
}

@Suite struct PortTests {
  private func move(_ c: String, _ script: [String: String] = [:]) -> String { Ports.move(c, from: 3000, to: 3007) { script[$0] } }

  @Test func theNamedPortIsReplaced() {
    #expect(move("next dev -p 3000") == "next dev -p 3007")
    #expect(move("PORT=3000 node server.js") == "PORT=3007 node server.js")
    #expect(move("python3 -m http.server 3000 --bind 127.0.0.1") == "python3 -m http.server 3007 --bind 127.0.0.1")
    #expect(move("cd /w/a30001 && vite --port=3000") == "cd /w/a30001 && vite --port=3007")
  }

  @Test func aCommandThatDoesntNameItGetsAFlagWhereOneWorks() {
    #expect(move("npm run dev", ["dev": "vite"]) == "npm run dev -- --port 3007")
    #expect(move("pnpm dev > /tmp/a.log 2>&1", ["dev": "next dev"]) == "pnpm dev -p 3007 > /tmp/a.log 2>&1")
    #expect(move("python3 -m http.server --bind 127.0.0.1") == "python3 -m http.server 3007 --bind 127.0.0.1")
    #expect(move("node server.js") == "node server.js")
    #expect(move("npm run dev", ["dev": "node server.js"]) == "npm run dev")
  }

  @Test func readsThePortACommandNames() {
    #expect(Ports.named(in: "vite --port 5174 --host") == 5174)
    #expect(Ports.named(in: "PASTEUP_PORT=4412 node vite.js") == 4412)
    #expect(Ports.named(in: "uvicorn main:app --port 8002") == 8002)
    #expect(Ports.named(in: "mkdir -p 12 && npm run dev") != 3000)
    #expect(Ports.named(in: "npm run dev") == nil)
  }

  @Test func picksAPortNobodyUsesOrOwns() {
    #expect(Ports.free(after: 3000, avoiding: [3001]) { $0 == 3002 } == 3003)
    #expect(Ports.free(after: 3000) { _ in true } == nil)
  }
}

@Suite struct AskCopilotTests {
  private let items = [
    AskCopilot.Item(name: "Bakery | first\nlook", project: "bakery", date: Date(timeIntervalSince1970: 0)),
    AskCopilot.Item(name: "Trips", project: "trips", date: Date(timeIntervalSince1970: 0)),
    AskCopilot.Item(name: "Menu", project: "bakery", date: Date(timeIntervalSince1970: 0)),
  ]

  @Test func aNameCantBreakTheList() {
    let p = AskCopilot.prompt(question: "the \"old\"\none", items: items)
    #expect(p.contains("1 | Bakery   first look | bakery | "))
    #expect(p.contains("Question: \"the \"old\" one\""))
  }

  @Test func readsAnAnswer() {
    #expect(AskCopilot.parse(#"Sure: {"sure": true, "pages": [2, 1], "why": "It's the trip one."}"#, count: 3) == .found(1, others: [0], why: "It's the trip one."))
    #expect(AskCopilot.parse(#"{"sure": false, "pages": [3, 1], "why": ""}"#, count: 3) == .unsure([2, 0]))
    #expect(AskCopilot.parse(#"{"sure": true, "pages": [], "why": ""}"#, count: 3) == .nothing)
  }

  @Test func onlyPagesFromTheListCount() {
    #expect(AskCopilot.parse(#"{"sure": true, "pages": [9, 0, -1, 2, 2], "why": ""}"#, count: 3) == .found(1, others: [], why: ""))
    #expect(AskCopilot.parse(#"{"sure": true, "pages": [9], "why": ""}"#, count: 3) == .nothing)
    #expect(AskCopilot.parse("I can't help with that.", count: 3) == nil)
    #expect(AskCopilot.parse(#"{"sure": true, "pages": [1]}"#, count: 0) == .nothing)
  }
}

@Suite struct AgentAppTests {
  @Test func agentAppsStartYourServers() {
    #expect(Naming.isAgentApp("/Applications/Antigravity.app/Contents/MacOS/Electron"))
    #expect(Naming.isAgentApp("/Applications/Cursor.app/Contents/Frameworks/Cursor Helper (Plugin).app/Contents/MacOS/Cursor Helper (Plugin)"))
    #expect(!Naming.isAgentApp("/Applications/Spotify.app/Contents/MacOS/Spotify"))
    #expect(!Naming.isAgentApp("/usr/local/bin/node"))
  }

  @Test func theirOwnHelpersAreNotPages() {
    #expect(Naming.isAppHelper(["node", "/Users/me/.vscode/extensions/x/server.js"]))
    #expect(Naming.isAppHelper(["node", "/opt/typescript-language-server", "--stdio"]))
    #expect(!Naming.isAppHelper(["python3", "serve.py"]))
    #expect(!Naming.isAppHelper(["node", "/Users/me/Documents/Acme/node_modules/.bin/vite"]))
  }

  @Test func cloverBelongsToTheProjectItShows() throws {
    let env = ["PASTEUP_PORT": "4412", "PASTEUP_DESIGNS": "/w/My App/clover", "PASTEUP_PROJECT": "My App", "SECRET": "x"]
    let c = try #require(Clover.read(env: env))
    #expect(c.project == "/w/My App")
    #expect(c.command(running: "node vite.js") == "PASTEUP_PORT=4412 PASTEUP_DESIGNS='/w/My App/clover' PASTEUP_PROJECT='My App' node vite.js")
    #expect(Naming.isCleanCommand(c.command(running: "node vite.js")))
    #expect(Clover.read(env: ["PASTEUP_PORT": "4400"]) == nil)
  }
}

@Suite struct CloverHistoryTests {
  private func clover(port: UInt16, pid: Int32, project: String = "/w/Shop", known: Bool = true) -> Server {
    let p = ProcRef(pid: pid, startMicros: UInt64(pid))
    var s = Server(
      root: p, startedAt: Date(timeIntervalSince1970: 0), ports: [port], name: "Shop", projectDir: known ? project : "/w/Pasteup",
      command: known ? "PASTEUP_PORT=\(port) PASTEUP_DESIGNS=\(project)/clover node vite.js" : "node vite.js", commandDir: "/w/Pasteup",
      path: nil, isDevServer: true, processes: [p], executable: nil)
    s.isClover = known
    return s
  }

  @Test func anOldEntryMovesToItsProject() {
    var h = History()
    h.reconcile([clover(port: 4412, pid: 5, known: false)])
    h.reconcile([clover(port: 4412, pid: 5)])
    #expect(h.entries.count == 1)
    #expect(h.entries[0].projectDir == "/w/Shop")
    #expect(h.entries[0].command.hasPrefix("PASTEUP_PORT=4412 "))
  }

  @Test func aBorrowedPortIsNotSaved() throws {
    var h = History()
    h.reconcile([clover(port: 4412, pid: 5)])
    h.reconcile([])
    let id = try #require(h.entries.first?.id)
    h.reconcile([clover(port: 4413, pid: 6)], spawned: [6: id])
    #expect(h.entries.count == 1)
    #expect(h.entries[0].ports == [4413])
    #expect(h.entries[0].command.hasPrefix("PASTEUP_PORT=4412 "))
  }
}
