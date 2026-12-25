import AppKit
import LocoCore

/// A page in the panel: its picture, its name, and its project or date under it.
struct Tile: Identifiable, Equatable {
  /// The entry's UUID, `link:<url>`, or `app-…` for apps and macOS.
  let id: String
  let title: String
  let project: String
  let date: Date
  var row: Row?
  var link: HostedLink?
  /// The project's folder. Nil when it has none.
  var root: String?
  /// The same page from other folders.
  var copies: [UUID] = []
  var picture: PictureRef
  var work: Work?
  var problem: Problem?

  /// What the page is in the middle of.
  enum Work {
    /// On its way to the browser.
    case opening
    /// Coming up without opening, as with Start all.
    case starting
    /// Waiting for its turn to start.
    case waiting
    case stopping
  }

  struct Problem: Equatable {
    let text: String
    let hasLog: Bool
  }

  var isOpen: Bool { row?.group == .running }
  /// It spins.
  var busy: Bool { work != nil && work != .waiting }
  /// Stop all includes it: it's open, or on its way.
  var isStoppable: Bool { row.map { $0.canStop || $0.state == .starting || $0.state == .queued } ?? false }
  var entries: [UUID] { (row?.entryID).map { [$0] + copies } ?? [] }
}

/// Which picture shows, and the icon in its place when there is none.
struct PictureRef: Equatable {
  let ids: [Shot]
  let icon: Art.Icon
  struct Shot: Equatable {
    let id: UUID
    let taken: Date?
  }
}

/// The buttons on the empty screens, beside a heading and in a question.
enum PanelButton: String {
  case ask, allow, notNow, stopAsking, tryAgain, otherWords
  case startAll, stopAll, cancel, confirm
}

/// Asked before many pages stop or start at once, and before something is gone for good.
enum Question: Equatable {
  /// Nil is every open page.
  case stopAll(String?)
  case startAll(String)
  case remove(String)
}

/// The words of a question.
struct Popup: Equatable {
  let title: String
  let text: String
  let action: String
}

/// Where a question to Copilot stands. `found` and `unsure` hold tile ids.
enum Ask: Equatable {
  case none, consent, looking
  case found(String, others: [String], why: String)
  case unsure([String])
  case nothing, unreachable
}

/// What the panel shows right now, worked out in one place, so the view, the keyboard and the tests agree.
struct Screen: Equatable {
  struct Side: Equatable, Identifiable {
    /// Nil is the first place: Open now, or All hosted.
    let project: String?
    let title: String
    let open: Bool
    var id: String { "side:" + (project ?? "") }
  }
  enum Under: Equatable { case project, date, nothing }
  enum Body: Equatable {
    case grid([Tile], under: Under)
    case choose([Tile])
    case found(Tile, others: [Tile], why: String)
    case empty(Art, title: String, text: String?, buttons: [PanelButton])
  }

  var sides: [Side]
  var picked: String?
  var body: Body
  /// The line under search results: "Not here?" and a button.
  var footer: PanelButton?
  /// The place's name, above its pages.
  var heading: String?
  /// The buttons beside it.
  var actions: [PanelButton] = []
  /// "1 of 12 open", while Start all works.
  var progress: String?

  static let apps = "Apps and macOS"
  static let columns = 3
  /// Start all asks first past this many pages.
  static let startLimit = 6

  var tiles: [Tile] {
    switch body {
    case .grid(let t, _), .choose(let t): t
    case .found(let t, let others, _): [t] + others
    case .empty: []
    }
  }
  var isResults: Bool { if case .grid = body { true } else { false } }
  /// What Return presses on a screen with no pages.
  var primary: PanelButton? {
    if case .empty(_, _, _, let b) = body { b.last } else { nil }
  }
}

extension Model {
  // MARK: Tiles

  /// Every local page, open ones first, then the ones seen last.
  var localTiles: [(tile: Tile, hidden: Bool)] {
    let running = running
    let rows = Dictionary(running.compactMap { r in r.entryID.map { ($0, r) } }) { a, _ in a }
    let byID = Dictionary(history.entries.map { ($0.id, $0) }) { a, _ in a }
    let entries = history.entries.filter { onlyPorts?.contains($0.port) ?? true }
    let pages = Pages.build(entries, open: Set(rows.keys), projectName: projectName, exists: folderExists)
    return pages.compactMap { p in
      guard let e = byID[p.main] else { return nil }
      return (tile(p, e, rows[p.main] ?? stoppedRow(e), byID), p.hidden)
    }
  }

  private func tile(_ p: Pages.Page, _ e: HistoryEntry, _ row: Row, _ byID: [UUID: HistoryEntry]) -> Tile {
    let there = folderExists(e.projectDir)
    let problem = row.group == .stopped ? problem(e, row: row, folder: there) : nil
    let icon: Art.Icon = !there ? .folderGone : problem != nil ? .crashed : Pages.isService(e) ? .service : .noPicture
    // Its own picture first, else one of the same page from another folder. A bare list of files says nothing.
    let shots = !showPreviews ? [] : ([e] + p.copies.compactMap { byID[$0] })
      .filter { $0.snapshotAt != nil && !($0.title ?? "").hasPrefix("Directory listing for") }.prefix(4)
    let onWay = opening.contains(e.id)
    let work: Tile.Work? = switch row.state {
    // A restart stops it only to start it again.
    case .stopping: if case .stopping(_, _, true)? = busy[e.id] { .opening } else { .stopping }
    case .starting: onWay ? .opening : .starting
    case .queued: onWay ? .opening : .waiting
    case .idle, .force: onWay ? .opening : nil
    }
    return Tile(
      id: row.id, title: p.title, project: p.project, date: e.lastSeenAt, row: row, root: p.root, copies: p.copies,
      picture: PictureRef(ids: shots.map { .init(id: $0.id, taken: $0.snapshotAt) }, icon: icon), work: work, problem: problem)
  }

  /// Why the last start failed, in words that don't need a port or an exit code. Old ones are left out.
  private func problem(_ e: HistoryEntry, row: Row, folder: Bool) -> Tile.Problem? {
    guard let failure = e.failure else { return nil }
    if !folder { return .init(text: "Folder deleted", hasLog: false) }
    guard Date().timeIntervalSince(e.stoppedAt ?? .distantPast) < 86400 else { return nil }
    if failure == "Timed out" { return .init(text: "Took too long", hasLog: row.hasLog) }
    if failure.hasPrefix("Script not found") { return .init(text: "Its file is gone", hasLog: false) }
    if failure.hasPrefix("Stopped: used") { return .init(text: "Used too much memory", hasLog: row.hasLog) }
    if failure.hasPrefix("Stopped: ") { return .init(text: "Ran away, stopped", hasLog: row.hasLog) }
    if failure.hasPrefix("Needs ") { return .init(text: "Needs another page", hasLog: false) }
    if failure == "No free port" || failure == "Couldn't start" { return .init(text: "Couldn't start", hasLog: false) }
    return .init(text: "It crashed", hasLog: row.hasLog)
  }

  var hostedTiles: [Tile] {
    hosted.map { l in
      let local = localEntry(for: l)
      var shots: [PictureRef.Shot] = []
      if l.snapshotAt != nil { shots.append(.init(id: l.id, taken: l.snapshotAt)) }
      if let local, local.snapshotAt != nil { shots.append(.init(id: local.id, taken: local.snapshotAt)) }
      return Tile(
        id: "link:" + l.url, title: l.title, project: hostedProject(l), date: l.deployedAt ?? .distantPast, link: l,
        picture: PictureRef(ids: shots, icon: .hosted))
    }
  }

  private var appTiles: [Tile] {
    appRows.map { Tile(id: $0.id, title: $0.name, project: Screen.apps, date: $0.time, row: $0, picture: PictureRef(ids: [], icon: .service)) }
  }

  /// How many pages are open, for the tab and the menu bar.
  var openCount: Int { running.count }

  func tile(_ id: String?) -> Tile? {
    guard let id else { return nil }
    if id.hasPrefix("link:") { return hostedTiles.first { $0.id == id } }
    if let t = localTiles.first(where: { $0.tile.id == id })?.tile { return t }
    if let t = appTiles.first(where: { $0.id == id }) { return t }
    // One of a page's copies, which search can show in its place.
    guard let uuid = UUID(uuidString: id), let t = localTiles.first(where: { $0.tile.copies.contains(uuid) })?.tile else { return nil }
    return swap(t, to: uuid)
  }

  /// The same page, opened from another of its folders.
  private func swap(_ t: Tile, to id: UUID) -> Tile? {
    guard let e = history[id] else { return nil }
    let p = Pages.Page(main: id, copies: t.entries.filter { $0 != id }, title: t.title, project: t.project, root: t.root, hidden: false)
    let row = running.first { $0.entryID == id } ?? stoppedRow(e)
    return tile(p, e, row, Dictionary(history.entries.map { ($0.id, $0) }) { a, _ in a })
  }

  // MARK: Places

  /// The pages of a place, in the order they show: everything open, or a project's.
  func pages(in project: String?) -> [Tile] { pages(in: project, of: localTiles.filter { !$0.hidden }.map(\.tile)) }

  private func pages(in project: String?, of tiles: [Tile]) -> [Tile] {
    guard let project else { return tiles.filter(\.isOpen) }
    return tiles.filter { $0.project == project }.enumerated()
      .sorted { (pageOrder[$0.element.id] ?? -1, $0.offset) < (pageOrder[$1.element.id] ?? -1, $1.offset) }.map(\.element)
  }

  /// Start all starts it. A page saved with a script that does more than start it needs its own yes, so it's left out,
  /// and so are the pages of no project, which have nothing to do with each other.
  private func isStartable(_ t: Tile) -> Bool {
    guard !t.isOpen, t.project != Pages.noProject, let e = t.row?.entryID.flatMap({ history[$0] }) else { return false }
    return Naming.isCleanCommand(e.command)
  }

  func stoppable(in project: String? = nil) -> [UUID] { pages(in: project).filter(\.isStoppable).compactMap { $0.row?.entryID } }
  func startable(in project: String) -> [UUID] { pages(in: project).filter(isStartable).compactMap { $0.row?.entryID } }

  /// The projects as they stand now, whatever their held order.
  var projectsNow: [String] { sides(localTiles.filter { !$0.hidden }.map(\.tile), first: nil).map(\.title) }

  /// The heading and its buttons: Start all when something is stopped, Stop all when something is open.
  private func headed(_ s: Screen, _ project: String?, _ tiles: [Tile]) -> Screen {
    var s = s
    s.heading = project ?? "Open now"
    let stop: [PanelButton] = tiles.contains(where: \.isStoppable) ? [.stopAll] : []
    guard project != nil else { s.actions = stop; return s }
    let left = tiles.filter(isStartable).count
    if tiles.contains(where: { $0.row?.entryID.map(startingAll.contains) ?? false }) {
      s.actions = stop
      s.progress = "\(tiles.filter { $0.isOpen && $0.work == nil }.count) of \(tiles.filter(\.isOpen).count + left) open"
    } else {
      s.actions = (left > 0 ? [.startAll] : []) + stop
    }
    return s
  }

  // MARK: Questions

  /// What the question says. Nil once there's nothing left to ask about.
  var popup: Popup? {
    switch question {
    case nil: return nil
    case .stopAll(let project)?:
      let n = stoppable(in: project).count
      guard n > 0 else { return nil }
      let pages = n == 1 ? "1 page" : "\(n) pages"
      return Popup(
        title: project.map { "Stop \(pages) in \($0)?" } ?? (n == 1 ? "Stop 1 page?" : "Stop all \(pages)?"),
        text: n == 1 ? "You can start it again." : "You can start them again.", action: n == 1 ? "Stop" : "Stop all")
    case .startAll(let project)?:
      let n = startable(in: project).count
      return n == 0 ? nil : Popup(title: n == 1 ? "Start 1 page?" : "Start all \(n) pages?", text: "They start two at a time.", action: "Start all")
    case .remove(let id)?:
      return tile(id)?.row?.canRemove == true ? Popup(title: "Remove from history?", text: "This can’t be undone.", action: "Remove") : nil
    }
  }

  private func answerYes() {
    let q = question
    dismissQuestion()
    switch q {
    case nil: break
    case .stopAll(let project)?: stop(stoppable(in: project))
    case .startAll(let project)?: startAll(project)
    case .remove(let id)?: if let t = tile(id) { remove(t.entries) }
    }
  }

  // MARK: Screen

  var screen: Screen {
    if searching { return searchScreen }
    if tab == .hosted {
      let tiles = hostedTiles
      if tiles.isEmpty { return Screen(sides: [], body: .empty(.nothingHosted, title: "Nothing hosted yet", text: nil, buttons: [])) }
      let sides = sides(tiles, first: "All hosted")
      let picked = sides.contains { $0.project == hostedPlace } ? hostedPlace : nil
      return Screen(
        sides: sides, picked: picked, body: .grid(picked.map { p in tiles.filter { $0.project == p } } ?? tiles, under: picked == nil ? .project : .nothing),
        heading: picked ?? "All hosted")
    }
    let tiles = localTiles.filter { !$0.hidden }.map(\.tile), apps = appTiles
    let sides = localSides(tiles, apps: apps)
    let picked = sides.contains { $0.project == place } ? place : nil
    if let picked {
      if picked == Screen.apps { return Screen(sides: sides, picked: picked, body: .grid(apps, under: .nothing), heading: picked) }
      let pages = pages(in: picked, of: tiles)
      return headed(Screen(sides: sides, picked: picked, body: .grid(pages, under: .nothing)), picked, pages)
    }
    return openNow(sides, tiles)
  }

  private func openNow(_ sides: [Screen.Side], _ tiles: [Tile]) -> Screen {
    let open = pages(in: nil, of: tiles)
    if open.isEmpty { return Screen(sides: sides, body: .empty(.nothingOpen, title: "Nothing open", text: nil, buttons: [])) }
    return headed(Screen(sides: sides, body: .grid(open, under: .project)), nil, open)
  }

  /// Projects with something open first, then the ones used last. Tiles already come in that order.
  private func sides(_ tiles: [Tile], first: String?) -> [Screen.Side] {
    var names: [String] = []
    var open = Set<String>()
    for t in tiles {
      if !names.contains(t.project) { names.append(t.project) }
      if t.isOpen { open.insert(t.project) }
    }
    let order = names.filter { open.contains($0) && $0 != Pages.noProject } + names.filter { !open.contains($0) || $0 == Pages.noProject }
    return (first.map { [Screen.Side(project: nil, title: $0, open: false)] } ?? [])
      + order.map { Screen.Side(project: $0, title: $0, open: open.contains($0)) }
  }

  private func localSides(_ tiles: [Tile], apps: [Tile]) -> [Screen.Side] {
    var out = sides(tiles, first: "Open now")
    // The first is Open now. A project that wasn't there yet comes right after it.
    if !sideOrder.isEmpty {
      out = [out[0]] + out.dropFirst().enumerated()
        .sorted { (sideOrder[$0.element.title] ?? -1, $0.offset) < (sideOrder[$1.element.title] ?? -1, $1.offset) }.map(\.element)
    }
    return out + (apps.isEmpty ? [] : [Screen.Side(project: Screen.apps, title: Screen.apps, open: false)])
  }

  private var searchScreen: Screen {
    let all = localTiles
    let tiles = all.filter { !$0.hidden }.map(\.tile)
    let sides = localSides(tiles, apps: appTiles)
    func empty(_ art: Art, _ title: String, _ text: String? = nil, _ buttons: PanelButton...) -> Screen {
      Screen(sides: sides, body: .empty(art, title: title, text: text, buttons: buttons))
    }
    switch ask {
    case .consent:
      return empty(.ask, "Ask GitHub Copilot?", "It gets the names, projects and dates of your pages. Pictures and commands stay on your Mac.", .notNow, .allow)
    case .looking: return empty(.looking, "Looking through your pages", nil, .stopAsking)
    case .nothing: return empty(.notFound, "Copilot couldn’t find it", nil, .otherWords)
    case .unreachable: return empty(.noCopilot, "Can’t reach Copilot", nil, .tryAgain)
    case let .found(id, others, why):
      if let t = tile(id) { return Screen(sides: sides, picked: t.project, body: .found(t, others: others.compactMap(tile), why: why)) }
    case .unsure(let ids):
      let found = ids.compactMap(tile)
      let same = found.dropFirst().allSatisfy { $0.project == found.first?.project } ? found.first?.project : nil
      if !found.isEmpty { return Screen(sides: sides, picked: same, body: .choose(found), footer: .otherWords, heading: found.count == 1 ? "This one?" : "Which one?") }
    case .none: break
    }
    guard isSearching else { return openNow(sides, tiles) }
    let found = matches(all)
    if found.isEmpty { return empty(.noMatch, "No page has these words", nil, .ask) }
    let within = self.sides(found, first: nil)
    let picked = within.contains { $0.project == searchPlace } ? searchPlace : nil
    return Screen(sides: within, picked: picked, body: .grid(picked.map { p in found.filter { $0.project == p } } ?? found, under: .project), footer: .ask)
  }

  /// Pages with every word, best first. A page is found by any of its copies, and that copy is the one that opens.
  /// Jobs, services and deleted folders come up only when nothing else does.
  private func matches(_ all: [(tile: Tile, hidden: Bool)]) -> [Tile] {
    let words = Search.words(query)
    let byID = Dictionary(history.entries.map { ($0.id, $0) }) { a, _ in a }
    func rank(_ t: Tile, _ e: HistoryEntry) -> Int? {
      Search.match(Search.Fields(
        name: t.title, ports: e.ports, project: t.project, folder: shortened(e.projectDir), command: shortened(e.command), title: e.title), words: words)?.rank
    }
    func found(_ tiles: [Tile]) -> [(Int, Tile)] {
      tiles.compactMap { t in
        if let r = t.row, let id = r.entryID, let e = byID[id] {
          if let n = rank(t, e) { return (n, t) }
          for c in t.copies { if let e = byID[c], let n = rank(t, e), let s = swap(t, to: c) { return (n, s) } }
          return nil
        }
        return Search.match(Search.Fields(name: t.title, project: t.project, folder: t.link?.folder.map(shortened) ?? "", command: t.link?.url ?? ""), words: words).map { ($0.rank, t) }
      }
    }
    var out = found(all.filter { !$0.hidden }.map(\.tile)) + found(appTiles) + found(hostedTiles)
    if out.isEmpty { out = found(all.filter(\.hidden).map(\.tile)) }
    return out.enumerated().sorted { ($0.element.0, $0.offset) < ($1.element.0, $1.offset) }.map(\.element.1)
  }

  // MARK: Keyboard

  /// The arrow keys: across and down the pages, left to the projects, up to the buttons beside the heading, and down to
  /// the button under the pages. With a question up, they go between its two answers.
  func move(dx: Int, dy: Int) {
    if question != nil {
      keyboardDriven = true
      hot = nil
      if highlight == nil { highlight = "btn:cancel" } else if dx != 0 { highlight = dx > 0 ? "btn:confirm" : "btn:cancel" }
      return
    }
    let s = screen
    let tiles = s.tiles.map(\.id), sides = s.sides.map(\.id)
    keyboardDriven = true
    hot = nil
    let cols = Screen.columns
    if let h = highlight, let i = s.actions.firstIndex(where: { "btn:" + $0.rawValue == h }) {
      if dy > 0 { highlight = tiles.first }
      else if dx != 0, s.actions.indices.contains(i + dx) { highlight = "btn:" + s.actions[i + dx].rawValue }
      return
    }
    if let h = highlight, let i = sides.firstIndex(of: h) {
      if dx > 0 { highlight = tiles.first ?? s.primary.map { "btn:" + $0.rawValue }; return }
      guard dy != 0 else { return }
      let next = s.sides[max(0, min(sides.count - 1, i + dy))]
      highlight = next.id
      // Moving through the projects shows each one, except in search, where that would drop the results.
      if !searching { if tab == .hosted { hostedPlace(next.project) } else { place(next.project) } }
      return
    }
    guard let h = highlight, let i = tiles.firstIndex(of: h) else {
      if dx < 0, !sides.isEmpty { highlight = "side:" + (s.picked ?? "") ; if !sides.contains(highlight!) { highlight = sides.first }; return }
      if highlight?.hasPrefix("btn:") == true, dy < 0, let last = tiles.last { highlight = last; return }
      highlight = tiles.first ?? s.primary.map { "btn:" + $0.rawValue }
      return
    }
    // The page Copilot found sits on its own above the others.
    if case .found = s.body {
      if i == 0 { if dy > 0, tiles.count > 1 { highlight = tiles[1] } } else if dy < 0 { highlight = tiles[0] }
      else if dx != 0 { highlight = tiles[max(1, min(tiles.count - 1, i + dx))] }
      return
    }
    if dx < 0, i % cols == 0 { if !sides.isEmpty { highlight = sides.contains("side:" + (s.picked ?? "")) ? "side:" + (s.picked ?? "") : sides.first }; return }
    if dx > 0, i % cols == cols - 1 { return }
    if dy < 0, i < cols, let b = s.actions.last { highlight = "btn:" + b.rawValue; return }
    let j = i + dx + dy * cols
    if j >= 0, j < tiles.count { highlight = tiles[j] }
    else if dy > 0 {
      if j / cols < (tiles.count + cols - 1) / cols { highlight = tiles.last }
      else if let f = s.footer { highlight = "btn:" + f.rawValue }
    }
  }

  /// Return, or Space: opens what's picked. With nothing picked, the first result, or the one thing left to do.
  /// It never answers a question by itself: that takes a click, or an arrow key first.
  func pressReturn() {
    if let h = highlight {
      if h.hasPrefix("btn:") { if let b = PanelButton(rawValue: String(h.dropFirst(4))) { perform(.button(b)) } }
      else { perform(.primary(h)) }
      return
    }
    guard searching, question == nil else { return }
    let s = screen
    if let first = s.tiles.first, isSearching { perform(.primary(first.id)) }
    else if let b = s.primary, [.ask, .tryAgain, .otherWords].contains(b) { perform(.button(b)) }
  }

  // MARK: Buttons

  func press(_ b: PanelButton) {
    highlight = nil
    hot = nil
    switch b {
    case .ask, .tryAgain: if askAllowed { startAsking() } else { setAsk(.consent) }
    case .allow: allowAsking(); startAsking()
    case .notNow, .stopAsking: stopAsking()
    case .stopAll: ask(.stopAll(screen.picked), at: Metrics.questionAt)
    case .startAll:
      guard let project = screen.picked else { return }
      if startable(in: project).count > Screen.startLimit { ask(.startAll(project), at: Metrics.questionAt) } else { startAll(project) }
    case .cancel: dismissQuestion()
    case .confirm: answerYes()
    case .otherWords:
      stopAsking()
      if let field = searchField { field.window?.makeFirstResponder(field); field.selectText(nil) }
    }
  }

  // MARK: Copilot

  func stopAsking() {
    asking?.cancel()
    asking = nil
    setAsk(.none)
  }

  private func startAsking() {
    asking?.cancel()
    let tiles = localTiles.filter { !$0.hidden }.map(\.tile).prefix(AskCopilot.limit)
    let items = tiles.map { AskCopilot.Item(name: $0.title, project: $0.project, date: $0.date) }
    let ids = tiles.map(\.id)
    setAsk(.looking)
    asking = AskProcess(question: query, items: items) { [weak self] answer in
      guard let self else { return }
      self.asking = nil
      switch answer {
      case nil: self.setAsk(.unreachable)
      case .nothing?: self.setAsk(.nothing)
      case .unsure(let n)?: self.setAsk(.unsure(n.map { ids[$0] }))
      case let .found(n, others, why)?:
        self.setAsk(.found(ids[n], others: others.map { ids[$0] }, why: why))
        // It's sure, so the page opens. The others stay on show until it has.
        self.perform(.primary(ids[n]))
      }
    }
  }
}

/// One question to the `copilot` command. It runs in an empty folder, with no tools and no instructions but the question.
@MainActor
final class AskProcess {
  private var process: Process?
  private var timer: Timer?
  private var done: ((AskCopilot.Answer?) -> Void)?

  init(question: String, items: [AskCopilot.Item], done: @escaping (AskCopilot.Answer?) -> Void) {
    self.done = done
    #if TEST_HOOKS
    // Tests answer from a file, so nothing is sent.
    let stub = ProcessInfo.processInfo.environment["LOCO_COPILOT"]
    #else
    let stub: String? = nil
    #endif
    let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Loco Loco/Ask")
    try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    guard !items.isEmpty, let tool = stub ?? AskCopilot.find() else {
      DispatchQueue.main.async { [weak self] in self?.end(items.isEmpty ? .nothing : nil) }
      return
    }
    let p = Process()
    p.executableURL = URL(fileURLWithPath: tool)
    p.arguments = [
      "-p", AskCopilot.prompt(question: question, items: items), "-s", "--model", "claude-opus-5.5", "--reasoning-effort", "medium",
      "--available-tools=", "--disable-builtin-mcps", "--no-custom-instructions", "--no-ask-user", "--no-auto-update", "--no-color",
    ]
    p.currentDirectoryURL = folder
    var env = ProcessInfo.processInfo.environment
    // An npm install of it needs node, which sits beside it.
    env["PATH"] = (tool as NSString).deletingLastPathComponent + ":/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin"
    p.environment = env
    let out = Pipe()
    p.standardOutput = out
    p.standardError = FileHandle.nullDevice
    p.standardInput = FileHandle.nullDevice
    let count = items.count
    do { try p.run() } catch { DispatchQueue.main.async { [weak self] in self?.end(nil) }; return }
    process = p
    let reader = out.fileHandleForReading
    Task.detached { [weak self] in
      let text = String(decoding: reader.readDataToEndOfFile(), as: UTF8.self)
      p.waitUntilExit()
      let answer = p.terminationStatus == 0 ? AskCopilot.parse(text, count: count) : nil
      await self?.end(answer)
    }
    timer = Timer.scheduledTimer(withTimeInterval: 90, repeats: false) { [weak self] _ in MainActor.assumeIsolated { self?.end(nil) } }
  }

  func cancel() {
    done = nil
    end(nil)
  }

  private func end(_ answer: AskCopilot.Answer?) {
    timer?.invalidate()
    if let process, process.isRunning { process.terminate() }
    process = nil
    let done = done
    self.done = nil
    done?(answer)
  }
}
