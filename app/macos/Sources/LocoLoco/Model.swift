import AppKit
import LocoCore
import Observation
import ServiceManagement

enum RowGroup: Sendable { case running, stopped }

enum RowAction: String, Sendable {
  case stop, restart, log, force, remove, copy

  var symbol: String {
    switch self {
    case .stop: "stop.fill"
    case .restart: "arrow.clockwise"
    case .log: "doc.text"
    case .force: "xmark.octagon"
    case .remove: "trash"
    case .copy: "doc.on.doc"
    }
  }

  var title: String {
    switch self {
    case .stop: "Stop"
    case .restart: "Restart"
    case .log: "Show log"
    case .force: "Force stop"
    case .remove: "Remove from history…"
    case .copy: "Copy link"
    }
  }
}

/// One server: running, or stopped and ready to start again.
struct Row: Identifiable, Equatable {
  enum State: Equatable { case idle, stopping, starting, force, queued }

  /// The history entry's UUID, or `app-<pid>-<start>` for app and macOS servers.
  let id: String
  let group: RowGroup
  let port: UInt16
  let ports: [UInt16]
  let name: String
  let folder: String
  /// Start time while running, stop time once stopped.
  let time: Date
  let failure: String?
  let state: State
  let entryID: UUID?
  let server: Server?
  let logPath: String?

  var hasLog: Bool { logPath.map { FileManager.default.fileExists(atPath: $0) } ?? false }
  var canStop: Bool { group == .running && entryID != nil && server != nil && state == .idle }
  var canRestart: Bool { entryID != nil && state == .idle && (group == .stopped || server != nil) }
  var canRemove: Bool { group == .stopped && entryID != nil && state == .idle }

  var url: URL { URL(string: "http://localhost:\(port)")! }

}

enum PanelTab: String { case local, hosted }

/// What the panel asks the controller to do.
enum Command {
  case primary(String)
  case action(String, RowAction)
  case menu(String, CGPoint?)
  /// A button on a screen, like Ask Copilot.
  case button(PanelButton)
  case more
  case settings
  case close
  /// Into the Dock.
  case minimize
}

enum Appearance: String, CaseIterable {
  case system, light, dark

  var title: String {
    switch self {
    case .system: "System"
    case .light: "Light"
    case .dark: "Dark"
    }
  }
}

@MainActor @Observable
final class Model {
  enum Busy {
    case stopping(procs: [ProcRef], since: Date, thenStart: Bool)
    case starting(pid: pid_t, since: Date)
  }

  /// A restart that starts what a server needs first, one at a time, each once the one before listens.
  struct Chain {
    /// Still to come up, in order. The server asked for is last.
    var ids: [UUID]
    /// The ones this chain started. One that's no longer starting and isn't up didn't make it.
    var started: Set<UUID> = []
    let since: Date
  }

  /// Where links are copied. Test copies have their own, so they leave yours alone.
  #if TEST_HOOKS
  static let clipboard = NSPasteboard(name: NSPasteboard.Name("com.rakshit.lococheck"))
  #else
  static let clipboard = NSPasteboard.general
  #endif

  // MARK: Settings

  private(set) var showCount: Bool
  private(set) var showAll: Bool
  /// How many days of stopped servers to keep.
  private(set) var historyDays: Int
  /// Project names you chose, by project folder.
  private(set) var projectNames: [String: String]
  /// Opens the panel in the middle of the screen from any app. Nil when turned off.
  private(set) var shortcut: Shortcut?
  private(set) var appearance: Appearance
  /// The panel shows what's behind it through glass instead of a solid surface.
  private(set) var transparent: Bool
  /// Read from macOS, which the user can change in System Settings too.
  private(set) var launchAtLogin = false
  /// Takes pictures of pages. Off, they show an icon.
  private(set) var showPreviews: Bool
  private(set) var tab: PanelTab

  // MARK: Servers and history

  private(set) var servers: [Server] = []
  private(set) var history: History
  private(set) var links: [ProcRef: UUID] = [:]
  private(set) var busy: [UUID: Busy] = [:]
  private(set) var forced: Set<UUID> = []
  /// Restarts waiting on the servers they need, needs first.
  private(set) var chains: [Chain] = []
  /// Servers waiting for a turn to start: at most `startLimit` start at once.
  private(set) var startQueue: [UUID] = []
  static let startLimit = 2
  /// Pages Start all is bringing up. They don't open in the browser.
  private(set) var startingAll: Set<UUID> = []
  /// Pages stopped before they were up. They count as stopping until every process is gone.
  private(set) var calledOff: Set<UUID> = []
  /// The port each starting server was given, so two that start together never share one.
  @ObservationIgnored private var startingPorts: [UUID: UInt16] = [:]
  /// A server Loco Loco started is stopped past this many processes or this much memory.
  static let brakeProcesses = 300
  static let brakeBytes: UInt64 = 6 << 30
  /// Hosted demos, hidden ones included.
  private(set) var hostedLinks: [HostedLink] = []
  /// The project picked on the left, by name. Nil is Open now, or All hosted.
  private(set) var place: String? {
    didSet { if place != oldValue { holdPages() } }
  }
  private(set) var hostedPlace: String?
  /// The question on show, and where its box goes. Nil when there's none.
  private(set) var question: Question?
  @ObservationIgnored private(set) var questionAt = CGPoint.zero
  /// The page whose link was just copied, for a moment.
  private(set) var copied: String?
  /// Where each page and project sat when it came on show. They keep their places while things start and stop,
  /// so nothing moves away from under the pointer.
  @ObservationIgnored private(set) var pageOrder: [String: Int] = [:]
  @ObservationIgnored private(set) var sideOrder: [String: Int] = [:]
  /// Set while search results are narrowed to one project.
  private(set) var searchPlace: String?
  /// Where a question to Copilot stands.
  private(set) var ask = Ask.none
  @ObservationIgnored var asking: AskProcess?
  /// Copilot may be sent page names, projects and dates. Asked once.
  private(set) var askAllowed: Bool
  /// Pages to show in the browser once they have loaded. They spin until then.
  private(set) var opening: Set<UUID> = []
  /// Opens a loaded page in the browser. Set by the controller.
  @ObservationIgnored var onLoaded: ((URL) -> Void)?
  /// Whether each folder is there, looked up once each time the panel opens.
  @ObservationIgnored private var folderCache: [String: Bool] = [:]
  /// The search field is open, in place of the tabs.
  private(set) var searching = false
  /// What's typed in it.
  private(set) var query = ""
  /// The field, so a key that lands on the input view can go back to it.
  @ObservationIgnored weak var searchField: NSTextField?
  /// Gives the keyboard back to the input view once the field is gone.
  @ObservationIgnored var restoreKeys: (() -> Void)?
  /// Set only by the test hooks, to show just these ports in screenshots. Scanning and history are unaffected.
  var onlyPorts: Set<UInt16>?

  // MARK: Pointer and keyboard

  /// The page or project under the pointer or picked with the arrow keys.
  var highlight: String?
  /// The button under the pointer: `btn:<name>`, `log:<page>`, `act:<page>` for the one on its picture, `win:<name>` for the
  /// window's own, `menu` or `search`.
  var hot: String?
  /// The button held down.
  var down: String?
  /// The page or project whose menu is open. It stays highlighted.
  var menuRow: String?
  var moreMenuOpen = false

  @ObservationIgnored var frames: [String: CGRect] = [:]
  @ObservationIgnored var pointer: CGPoint?
  /// A different row slid under a still pointer. Hover and clicks wait until the pointer moves.
  @ObservationIgnored var staleUnderPointer = false
  var keyboardDriven = false
  @ObservationIgnored var perform: (Command) -> Void = { _ in }
  @ObservationIgnored var onFrames: (() -> Void)?

  @ObservationIgnored var isOpen = false {
    didSet {
      guard isOpen != oldValue else { return }
      folderCache = [:]
      if isOpen { holdOrder(); orderIsOld = true; scanNow(); recheckLinks() } else { schedule(); SnapshotImages.forget() }
    }
  }

  /// The panel has the keyboard. Open without it, as when it was moved and left there, it looks around less often.
  var isKey = false {
    didSet {
      guard isKey != oldValue, isOpen else { return }
      if isKey { scanNow(); recheckLinks() } else { holdOrder() }
    }
  }
  /// You moved the panel, so it's a window, with a window's close and minimize buttons.
  var isWindow = false
  /// The panel opened on what the last scan saw, so the order is taken again after the next one.
  @ObservationIgnored private var orderIsOld = false
  @ObservationIgnored private var timer: Timer?
  @ObservationIgnored private var lastLinkWalk = Date.distantPast
  @ObservationIgnored private var walkingLinks = false
  /// The newest change in Rayfin's logs: seen, and the one a walk has answered. It walks once the logs go quiet.
  @ObservationIgnored private var logStamp: Date?
  @ObservationIgnored private var walkedStamp: Date?
  /// Old jobs were dropped from history on launch, so it needs saving.
  @ObservationIgnored private var clearedTasks = false
  @ObservationIgnored let snapshotter = Snapshotter()
  /// When each running server was first linked: process start on the first scan, else when it came up. Snapshots follow it.
  @ObservationIgnored private var cameUp: [UUID: Date] = [:]
  /// Entries whose saved command was checked for a served folder this session.
  @ObservationIgnored private var namesChecked: Set<UUID> = []
  @ObservationIgnored private var spawned: [pid_t: UUID] = [:]
  @ObservationIgnored private let watcher = ExitWatcher()
  /// Servers this session started, and when. The brake watches only these.
  @ObservationIgnored private var startedHere: [UUID: Date] = [:]
  /// Servers the brake is stopping, with the reason their row shows after.
  @ObservationIgnored private var braked: [UUID: String] = [:]
  /// Saved commands that do more than start the server, cleared to run once (see `Naming.isCleanCommand`).
  @ObservationIgnored private var approvedScripts: Set<UUID> = []
  /// Asks before running a saved command that does more than start the server. Set by the controller.
  @ObservationIgnored var askAboutScript: ((UUID) -> Void)?
  /// When macOS last said memory was low. Snapshots wait a while after.
  @ObservationIgnored private var memoryPressureAt = Date.distantPast
  @ObservationIgnored private var pressureSource: DispatchSourceMemoryPressure?
  @ObservationIgnored private var saveTimer: Timer?
  @ObservationIgnored private var scanning = false
  @ObservationIgnored private var rescan = false
  @ObservationIgnored private var firstScan = true
  @ObservationIgnored private var lastSave = Date.distantPast
  @ObservationIgnored private let home = NSHomeDirectory()
  /// Where project labels are worked out from. Test builds can point it at fixtures outside the real home folder.
  @ObservationIgnored private let projectHome: String = {
    #if TEST_HOOKS
    if let h = ProcessInfo.processInfo.environment["LOCO_PROJECT_HOME"] { return h }
    #endif
    return NSHomeDirectory()
  }()
  /// The history file. Test builds can point it at a copy, so checks leave the real one alone.
  @ObservationIgnored private let historyURL: URL = {
    #if TEST_HOOKS
    if let h = ProcessInfo.processInfo.environment["LOCO_HISTORY"] { return URL(fileURLWithPath: h) }
    #endif
    return History.defaultURL
  }()
  @ObservationIgnored private let linksURL: URL = {
    #if TEST_HOOKS
    if let h = ProcessInfo.processInfo.environment["LOCO_LINKS"] { return URL(fileURLWithPath: h) }
    #endif
    return Hosted.defaultURL
  }()
  /// Project folders found this session, by server folder. Nil when a folder has none.
  @ObservationIgnored private var rootCache: [String: String?] = [:]

  init() {
    let d = UserDefaults.standard
    d.register(defaults: [
      "showCount": true, "showAll": false, "historyDays": 30, "shortcut": Shortcut.standard.storage,
      "appearance": Appearance.system.rawValue, "transparent": false, "showPreviews": true,
      "panelTab": PanelTab.local.rawValue,
    ])
    showCount = d.bool(forKey: "showCount")
    showAll = d.bool(forKey: "showAll")
    historyDays = d.integer(forKey: "historyDays")
    projectNames = d.dictionary(forKey: "projectNames") as? [String: String] ?? [:]
    askAllowed = d.bool(forKey: "askAllowed")
    shortcut = Shortcut(storage: d.string(forKey: "shortcut") ?? "")
    appearance = Appearance(rawValue: d.string(forKey: "appearance") ?? "") ?? .system
    transparent = d.bool(forKey: "transparent")
    showPreviews = d.bool(forKey: "showPreviews")
    tab = PanelTab(rawValue: d.string(forKey: "panelTab") ?? "") ?? .local
    history = History(entries: [], days: d.integer(forKey: "historyDays"))
    history = History(entries: History.load(from: historyURL), days: historyDays)
    clearedTasks = history.removeTasks() > 0
    hostedLinks = Hosted.load(from: linksURL)
  }

  // MARK: Rows

  /// Servers that run, start or wait for a turn. Newest first.
  var running: [Row] {
    var out: [Row] = []
    var shown = Set<UUID>()
    let only = onlyPorts
    for s in servers where only?.contains(s.port) ?? true {
      guard s.isDevServer, let id = links[s.root], let e = history[id] else { continue }
      shown.insert(id)
      out.append(Row(
        id: id.uuidString, group: .running, port: s.port, ports: s.ports, name: e.name, folder: e.projectDir,
        time: e.startedAt, failure: nil, state: state(id), entryID: id, server: s, logPath: e.logPath))
    }
    func add(_ id: UUID, _ state: Row.State, since: Date) {
      guard !shown.contains(id), let e = history[id], only?.contains(e.port) ?? true else { return }
      shown.insert(id)
      out.append(Row(
        id: id.uuidString, group: .running, port: e.port, ports: e.ports, name: e.name, folder: e.projectDir,
        time: since, failure: nil, state: state, entryID: id, server: nil, logPath: e.logPath))
    }
    // Starting, not listening yet. Then the ones waiting for a server they need, and for a turn to start.
    for (id, b) in busy {
      if case let .starting(_, since) = b { add(id, .starting, since: since) }
      if case let .stopping(_, since, _) = b, calledOff.contains(id) { add(id, .stopping, since: since) }
    }
    for c in chains { for id in c.ids { add(id, .queued, since: c.since) } }
    for id in startQueue { add(id, .queued, since: Date()) }
    return out.sorted { ($1.time, $0.port, $0.id) < ($0.time, $1.port, $1.id) }
  }

  /// Apps and macOS services, for the setting that shows them.
  var appRows: [Row] {
    guard showAll else { return [] }
    return servers.filter { !$0.isDevServer && (onlyPorts?.contains($0.port) ?? true) }.map { s in
      Row(id: "app-\(s.root.pid)-\(s.root.startMicros)", group: .running, port: s.port, ports: s.ports, name: s.name,
          folder: s.projectDir, time: s.startedAt, failure: nil, state: .idle, entryID: nil, server: s, logPath: nil)
    }
  }

  /// A stopped server as a row.
  func stoppedRow(_ e: HistoryEntry) -> Row {
    Row(id: e.id.uuidString, group: .stopped, port: e.port, ports: e.ports, name: e.name, folder: e.projectDir,
        time: e.stoppedAt ?? e.lastSeenAt, failure: e.failure, state: .idle, entryID: e.id, server: nil, logPath: e.logPath)
  }

  func folderExists(_ path: String) -> Bool {
    if let hit = folderCache[path] { return hit }
    let there = isFolder(path)
    folderCache[path] = there
    return there
  }

  // MARK: Projects

  func projectName(_ root: String) -> String { projectNames[root] ?? Naming.projectName(root) }

  /// Finds the project of entries that don't have one yet, such as ones saved before labels existed.
  private func fillProjectRoots() -> Bool {
    var changed = false
    for e in history.entries where e.projectRoot == nil {
      let root: String?
      if let cached = rootCache[e.projectDir] { root = cached } else {
        root = Naming.projectRoot(dir: e.projectDir, home: projectHome)
        rootCache[e.projectDir] = root
      }
      guard let root else { continue }
      history[e.id]?.projectRoot = root
      changed = true
    }
    return changed
  }

  /// Names every server in the project's folder. An empty name, or the folder's own, goes back to the folder's.
  /// Two folders given one name share a place in the list.
  func renameProject(root: String, to newName: String) {
    let name = newName.trimmingCharacters(in: .whitespacesAndNewlines)
    projectNames[root] = name.isEmpty || name == Naming.projectName(root) ? nil : name
    UserDefaults.standard.set(projectNames, forKey: "projectNames")
    place = place == nil ? nil : projectName(root)
  }

  private func state(_ id: UUID) -> Row.State {
    switch busy[id] {
    case .stopping?: forced.contains(id) ? .force : .stopping
    case .starting?: .starting
    case nil: .idle
    }
  }

  // MARK: Search

  /// Words typed in the open field. Empty until there's something to look for, and the tab's own list shows.
  var isSearching: Bool { searching && !Search.words(query).isEmpty }

  /// Without the home folder, or your user name would match every server.
  func shortened(_ path: String) -> String { path.replacingOccurrences(of: projectHome, with: "~") }

  /// Opens the field. `text` is the key that started it, when typing did.
  func startSearch(_ text: String = "") {
    searching = true
    highlight = nil
    question = nil
    setQuery(text)
  }

  func setQuery(_ text: String) {
    guard text != query else { return }
    query = text
    question = nil
    searchPlace = nil
    stopAsking()
    hot = nil
    highlight = nil
  }

  func endSearch() {
    question = nil
    searching = false
    query = ""
    searchPlace = nil
    stopAsking()
    highlight = nil
    hot = nil
    restoreKeys?()
  }

  /// Shows a project's pages, or with nil the first place: Open now, or All hosted. With results on show, it narrows them.
  func pick(_ project: String?) {
    highlight = nil
    question = nil
    if isSearching, case .none = ask, screen.isResults {
      searchPlace = searchPlace == project ? nil : project
      return
    }
    if searching { endSearch() }
    if tab == .hosted { hostedPlace = project } else { place = project }
  }

  func place(_ project: String?) { place = project }
  func hostedPlace(_ project: String?) { hostedPlace = project }

  // MARK: Questions

  func ask(_ q: Question, at point: CGPoint) {
    questionAt = point
    question = q
    highlight = nil
    hot = nil
  }

  func dismissQuestion() {
    question = nil
    highlight = nil
    hot = nil
  }

  // MARK: Order

  /// Places as they are now. Called when the panel opens, and when it stays open and you go to another window.
  func holdOrder() {
    folderCache = [:]
    sideOrder = Dictionary(projectsNow.enumerated().map { ($1, $0) }) { a, _ in a }
    holdPages()
  }

  private func holdPages() {
    pageOrder = [:]
    guard let place else { return }
    pageOrder = Dictionary(pages(in: place).enumerated().map { ($1.id, $0) }) { a, _ in a }
  }

  private var snapshotIDs: Set<UUID> { Set(history.entries.map(\.id)).union(hostedLinks.map(\.id)) }

  // MARK: Hosted

  /// Newest deploy first.
  var hosted: [HostedLink] {
    hostedLinks.filter { $0.hidden != true }.sorted { ($0.deployedAt ?? .distantPast, $1.title) > ($1.deployedAt ?? .distantPast, $0.title) }
  }

  func hostedProject(_ l: HostedLink) -> String {
    guard let folder = l.folder else { return Pages.noProject }
    let root: String?
    if let cached = rootCache[folder] { root = cached } else {
      root = Naming.projectRoot(dir: folder, home: projectHome)
      rootCache[folder] = root
    }
    return root.map(projectName) ?? Pages.noProject
  }

  var hostedCount: Int { hostedLinks.filter { $0.hidden != true }.count }

  func link(_ id: String?) -> HostedLink? {
    guard let id, id.hasPrefix("link:") else { return nil }
    return hostedLinks.first { $0.url == id.dropFirst(5) }
  }

  func setTab(_ t: PanelTab) {
    guard t != tab else { return }
    question = nil
    tab = t
    highlight = nil
    hot = nil
    UserDefaults.standard.set(t.rawValue, forKey: "panelTab")
  }

  func setAsk(_ a: Ask) { if ask != a { ask = a } }
  func allowAsking() {
    askAllowed = true
    UserDefaults.standard.set(true, forKey: "askAllowed")
  }

  private func saveLinks() { try? Hosted.save(hostedLinks, to: linksURL) }

  /// Finds deploy files in Documents, off the main thread. Spotlight answers in a moment; a full walk of the folder
  /// visits about 300,000 items, so it runs at most once a day, or when Spotlight can't answer.
  func walkLinks() {
    guard !walkingLinks else { return }
    walkingLinks = true
    lastLinkWalk = Date()
    let root = projectHome + "/Documents"
    let key = "lastFullLinkWalk"
    let fullDue = Date().timeIntervalSince(UserDefaults.standard.object(forKey: key) as? Date ?? .distantPast) > 86400
    Task.detached(priority: .utility) { [weak self] in
      var found = fullDue ? nil : Hosted.spotlight(under: root)
      if found == nil {
        found = Hosted.find(under: root)
        await MainActor.run { UserDefaults.standard.set(Date(), forKey: key) }
      }
      await self?.linksFound(found ?? [])
    }
  }

  private func linksFound(_ found: [HostedLink]) {
    walkingLinks = false
    updateLinks(found)
  }

  private func updateLinks(_ found: [HostedLink]) {
    let merged = Hosted.merge(saved: hostedLinks, found: found)
    guard merged != hostedLinks else { return }
    hostedLinks = merged
    saveLinks()
  }

  /// A walk on launch and hourly, and after a deploy: Rayfin writes a log as it runs, so one goes when the log goes quiet.
  private func checkLinks(now: Date) {
    let logs = NSHomeDirectory() + "/.rayfin/logs"
    let names = (try? FileManager.default.contentsOfDirectory(atPath: logs)) ?? []
    let stamp = names.compactMap { (try? FileManager.default.attributesOfItem(atPath: logs + "/" + $0))?[.modificationDate] as? Date }.max()
    let quiet = stamp != nil && stamp == logStamp && stamp != walkedStamp
    if quiet, walkedStamp != nil { walkLinks() }
    if quiet { walkedStamp = stamp }
    logStamp = stamp
    if now.timeIntervalSince(lastLinkWalk) > 3600 { walkLinks() }
  }

  /// On opening the panel, the known projects again. Reading them is quick.
  private func recheckLinks() {
    updateLinks(Set(hostedLinks.compactMap(\.folder)).flatMap(Hosted.read(folder:)))
  }

  func addLink(url: String, name: String) {
    let url = url.trimmingCharacters(in: .whitespacesAndNewlines)
    guard let parsed = URL(string: url), parsed.scheme?.hasPrefix("http") == true, let host = parsed.host else { return }
    let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
    if let i = hostedLinks.firstIndex(where: { $0.url == url }) {
      hostedLinks[i].hidden = nil
      if !name.isEmpty { hostedLinks[i].customName = name }
    } else {
      hostedLinks.append(HostedLink(url: url, name: name.isEmpty ? host : name))
    }
    saveLinks()
  }

  func renameLink(_ url: String, to name: String) {
    guard let i = hostedLinks.firstIndex(where: { $0.url == url }) else { return }
    let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
    hostedLinks[i].customName = name.isEmpty || name == hostedLinks[i].name ? nil : name
    saveLinks()
  }

  func hideLink(_ url: String) {
    guard let i = hostedLinks.firstIndex(where: { $0.url == url }) else { return }
    hostedLinks[i].hidden = true
    saveLinks()
  }

  /// Shows "Copied" on a page for a moment.
  func showCopied(_ id: String) {
    copied = id
    Task { [weak self] in
      try? await Task.sleep(for: .seconds(1.5))
      if self?.copied == id { self?.copied = nil }
    }
  }

  /// Plain links. With `named`, also as hyperlinks, which is what Teams and Outlook paste.
  func copy(_ items: [HostedLink], named: Bool = false) {
    let board = Self.clipboard
    board.clearContents()
    if named || items.count > 1 {
      func escape(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
      }
      let html = items.map { "<a href=\"\($0.url)\">\(escape($0.title))</a>" }.joined(separator: "<br>")
      board.declareTypes([.html, .string], owner: nil)
      board.setString(html, forType: .html)
      board.setString(items.map { "\($0.title): \($0.url)" }.joined(separator: "\n"), forType: .string)
    } else if let url = items.first?.url {
      board.setString(url, forType: .string)
    }
  }

  /// The local server behind a link: one in its folder, else on a port from its rayfin.yml. Running ones first.
  func localEntry(for l: HostedLink) -> HistoryEntry? {
    let up = linkedIDs
    let ports = Set(l.ports ?? []).subtracting(Hosted.genericPorts)
    let inFolder: (HistoryEntry) -> Bool = { e in
      guard let f = l.folder else { return false }
      return e.commandDir == f || e.commandDir.hasPrefix(f + "/") || e.projectDir == f
    }
    let found = history.entries.filter(inFolder)
    let all = found.isEmpty ? history.entries.filter { !ports.isDisjoint(with: $0.ports) } : found
    return all.max { a, b in
      (up.contains(a.id) ? 1 : 0, a.lastSeenAt) < (up.contains(b.id) ? 1 : 0, b.lastSeenAt)
    }
  }

  func isUp(_ e: HistoryEntry) -> Bool { linkedIDs.contains(e.id) }

  /// The hosted link of a local server, for its card and menu.
  func hostedLink(for e: HistoryEntry) -> HostedLink? {
    hostedLinks.filter { $0.hidden != true }.first { localEntry(for: $0)?.id == e.id }
  }

  // MARK: Needs

  private func listening(_ port: UInt16) -> Bool { servers.contains { $0.ports.contains(port) } }

  /// The server that answers on a port: the one running there, else one from the same project, else the newest.
  private func entry(forPort port: UInt16, near e: HistoryEntry) -> HistoryEntry? {
    let linked = linkedIDs
    let all = history.entries.filter { $0.id != e.id && $0.ports.contains(port) }
    if let r = all.first(where: { linked.contains($0.id) }) { return r }
    return all.max { a, b in
      (a.projectRoot == e.projectRoot ? 1 : 0, a.lastSeenAt) < (b.projectRoot == e.projectRoot ? 1 : 0, b.lastSeenAt)
    }
  }

  /// Needs first, depth first, then the server itself. Ones already listening are left out; a loop is cut where it closes.
  private func needOrder(_ id: UUID) -> [UUID] {
    var out: [UUID] = []
    var seen = Set<UUID>()
    func visit(_ id: UUID) {
      guard seen.insert(id).inserted, let e = history[id] else { return }
      for p in e.neededPorts where !listening(p) {
        if let n = entry(forPort: p, near: e) { visit(n.id) }
      }
      out.append(id)
    }
    visit(id)
    return out
  }

  private var queued: Set<UUID> { Set(chains.flatMap(\.ids)).union(startQueue) }
  private var startingCount: Int { busy.values.filter { if case .starting = $0 { true } else { false } }.count }

  // MARK: Settings

  func setShowCount(_ on: Bool) {
    showCount = on
    UserDefaults.standard.set(on, forKey: "showCount")
  }

  func setShowAll(_ on: Bool) {
    showAll = on
    UserDefaults.standard.set(on, forKey: "showAll")
  }

  /// Saves an empty string for none, so the ⌃⌥L default doesn't come back.
  func setShortcut(_ s: Shortcut?) {
    shortcut = s
    UserDefaults.standard.set(s?.storage ?? "", forKey: "shortcut")
  }

  func setAppearance(_ a: Appearance) {
    appearance = a
    UserDefaults.standard.set(a.rawValue, forKey: "appearance")
  }

  func setTransparent(_ on: Bool) {
    transparent = on
    UserDefaults.standard.set(on, forKey: "transparent")
  }

  func setShowPreviews(_ on: Bool) {
    showPreviews = on
    UserDefaults.standard.set(on, forKey: "showPreviews")
    if on { queueSnapshots() }
  }

  func refreshLaunchAtLogin() {
    let on = SMAppService.mainApp.status == .enabled
    if launchAtLogin != on { launchAtLogin = on }
  }

  func setLaunchAtLogin(_ on: Bool) throws {
    defer { refreshLaunchAtLogin() }
    if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
  }

  func setHistoryDays(_ n: Int) {
    historyDays = n
    UserDefaults.standard.set(n, forKey: "historyDays")
    history.days = n
    history.prune(keeping: Set(busy.keys))
    save()
  }

  func clearHistory() {
    history.clearStopped(keeping: Set(busy.keys).union(queued))
    save()
    Snapshotter.clean(keeping: snapshotIDs)
  }

  /// Forgets a stopped page and its copies, so it can't be opened from here. Their logs stay, as with Clear history.
  func remove(_ ids: [UUID]) {
    let gone = ids.filter { busy[$0] == nil && history.removeStopped($0) }
    guard !gone.isEmpty else { return }
    Snapshotter.clean(keeping: snapshotIDs)
    if let h = highlight, gone.contains(where: { $0.uuidString == h }) { highlight = nil }
    save()
  }

  // MARK: Scanning

  func begin() {
    if clearedTasks { save() }
    Snapshotter.clean(keeping: snapshotIDs)
    Task.detached(priority: .utility) { Launcher.removeEndedJobs() }
    let pressure = DispatchSource.makeMemoryPressureSource(eventMask: [.warning, .critical], queue: .main)
    pressure.setEventHandler { [weak self] in MainActor.assumeIsolated { self?.memoryPressureAt = Date() } }
    pressure.resume()
    pressureSource = pressure
    walkLinks()
    scanNow()
  }

  func scanNow() {
    timer?.invalidate()
    timer = nil
    guard !scanning else { rescan = true; return }
    scanning = true
    let home = self.home
    // What Loco Loco started or already lists stays a server, even young on a random port.
    let known = Set(spawned.keys).union(history.entries.filter(\.isRunning).flatMap { ($0.procs ?? []).map(\.pid) })
    Task.detached(priority: .userInitiated) { [weak self] in
      let found = Scanner.scan(home: home, known: known)
      await self?.finish(found)
    }
  }

  private func finish(_ found: [Server]) {
    scanning = false
    apply(found)
    if orderIsOld { orderIsOld = false; if isOpen { holdOrder() } }
    if rescan {
      rescan = false
      scanNow()
    } else {
      schedule()
    }
  }

  /// Quick while something is stopping or starting, every 2 seconds while the panel is in use, 5 while it's only open, else 10.
  private func schedule() {
    timer?.invalidate()
    guard !scanning else { return }
    let interval: TimeInterval = !busy.isEmpty || !chains.isEmpty ? 0.3 : !isOpen ? 10 : isKey ? 2 : 5
    let t = Timer(timeInterval: interval, repeats: false) { [weak self] _ in
      MainActor.assumeIsolated { self?.scanNow() }
    }
    t.tolerance = interval / 10
    RunLoop.main.add(t, forMode: .common)
    timer = t
  }

  private func apply(_ found: [Server]) {
    let now = Date()
    let result = history.reconcile(found, spawned: spawned, now: now, firstScan: firstScan, keeping: Set(busy.keys).union(queued))
    if servers != found { servers = found }
    if links != result.links { links = result.links }
    var changed = result.changed
    if renameServedFolders() { changed = true }
    if fillProjectRoots() { changed = true }
    if fillNeeds() { changed = true }
    let up = Set(result.links.values)
    for id in up where cameUp[id] == nil { cameUp[id] = firstScan ? history[id]?.startedAt ?? now : now }
    for id in cameUp.keys where !up.contains(id) { cameUp[id] = nil }
    firstScan = false

    let linked = Set(result.links.values)
    for (id, b) in busy {
      switch b {
      case let .stopping(procs, since, thenStart):
        if calledOff.contains(id), !linked.contains(id), !Launcher.alive(procs).isEmpty, now.timeIntervalSince(since) < 8 {
          // It isn't listening, but it would be soon if it were left to run.
          if now.timeIntervalSince(since) >= 4 { Launcher.signal(procs, SIGKILL) }
        } else if !linked.contains(id) {
          busy[id] = nil
          calledOff.remove(id)
          forced.remove(id)
          if let reason = braked.removeValue(forKey: id) { fail(id, reason); changed = true }
          // An earlier version may have run it as a launchd job.
          Launcher.removeJob(of: id)
          if thenStart { startWithNeeds(id) }
        } else if braked[id] != nil, now.timeIntervalSince(since) >= 3 {
          forceStop(id)
        } else if !forced.contains(id), now.timeIntervalSince(since) >= 5 {
          forced.insert(id)
        }
      case let .starting(pid, since):
        if linked.contains(id) {
          busy[id] = nil
          changed = true
          if opening.contains(id) { showWhenLoaded(id) }
        } else if now.timeIntervalSince(since) >= 60 {
          // Everything it started, including children in their own process groups.
          if let info = Proc.info(pid) { Launcher.signal(Scanner.tree(of: ProcRef(pid: pid, startMicros: info.startMicros)), SIGTERM) }
          fail(id, "Timed out")
        }
      }
    }
    startingPorts = startingPorts.filter { id, _ in if case .starting? = busy[id] { true } else { false } }
    brake(found, links: result.links, now: now)
    for id in startedHere.keys where busy[id] == nil && !linked.contains(id) { startedHere[id] = nil }
    drainStarts()
    advanceChains()
    let coming = startingAll.filter { busy[$0] != nil || queued.contains($0) }
    if coming != startingAll { startingAll = coming }
    if question != nil, popup == nil { dismissQuestion() }
    queueSnapshots()
    checkLinks(now: now)
    if changed || (!result.links.isEmpty && now.timeIntervalSince(lastSave) > 60) { save() }
  }

  /// Stops a server this session started once it runs away: too many processes, or too much memory.
  /// Its row says why. Servers started elsewhere are left alone.
  private func brake(_ found: [Server], links: [ProcRef: UUID], now: Date) {
    guard !startedHere.isEmpty else { return }
    for s in found {
      guard let id = links[s.root], let since = startedHere[id], busy[id] == nil, braked[id] == nil else { continue }
      let seconds = Int(now.timeIntervalSince(since))
      let took = seconds < 60 ? "\(max(1, seconds)) s" : "\(seconds / 60) min"
      let reason: String
      if s.processes.count > Self.brakeProcesses {
        reason = "Stopped: \(s.processes.count.formatted()) processes in \(took)"
      } else {
        let bytes = s.processes.reduce(UInt64(0)) { $0 + (Proc.footprint($1.pid) ?? 0) }
        guard bytes > Self.brakeBytes else { continue }
        reason = "Stopped: used \((Double(bytes) / Double(1 << 30)).formatted(.number.precision(.fractionLength(1)))) GB"
      }
      braked[id] = reason
      stop(id)
    }
  }

  /// Names a static server after the folder it serves, for entries saved before names followed it (see `Naming.servedFolder`).
  private func renameServedFolders() -> Bool {
    var changed = false
    for e in history.entries where !namesChecked.contains(e.id) {
      namesChecked.insert(e.id)
      guard let served = Naming.servedFolder(command: e.command, cwd: e.commandDir), served.hasPrefix(projectHome + "/") else { continue }
      let dir = Naming.project(cwd: served, home: projectHome).dir
      guard dir != e.projectDir else { continue }
      history[e.id]?.projectDir = dir
      history[e.id]?.name = Naming.baseName(dir)
      history[e.id]?.projectRoot = nil
      changed = true
    }
    return changed
  }

  /// Looks for what each server needs, once per command.
  private func fillNeeds() -> Bool {
    var changed = false
    for e in history.entries where e.needs == nil {
      history[e.id]?.needs = Needs.ports(command: e.command, dirs: [e.commandDir, e.projectDir], own: e.ports, home: home)
      changed = true
    }
    return changed
  }

  // MARK: Snapshots

  /// Takes a snapshot a minute after a server comes up, and again when the panel is open and it's an hour old.
  /// Each one loads the page, which a dev server may compile, so they wait while anything starts or stops
  /// and for 5 minutes after macOS says memory is low.
  private func queueSnapshots() {
    guard showPreviews, busy.isEmpty, chains.isEmpty, startQueue.isEmpty,
          Date().timeIntervalSince(memoryPressureAt) > 300 else { return }
    let now = Date()
    for (id, up) in cameUp {
      guard let e = history[id], !snapshotter.isBusy(id), Naming.isCleanCommand(e.command) else { continue }
      let taken = e.snapshotAt ?? .distantPast
      let fresh = taken < up && now.timeIntervalSince(up) >= 60
      let stale = isOpen && isKey && now.timeIntervalSince(taken) > 3600
      guard fresh || stale else { continue }
      snapshotter.take(id, port: e.port, done: saveSnapshot(id))
    }
    // A hosted link: its built site, read from its folder, once per deploy. The page itself needs a sign-in.
    for l in hostedLinks where !snapshotter.isBusy(l.id) && (l.snapshotAt ?? .distantPast) < (l.deployedAt ?? .distantPast) {
      guard let folder = l.folder, let build = l.buildFolder, case let site = folder + "/" + build,
            FileManager.default.fileExists(atPath: site + "/index.html") else { continue }
      snapshotter.take(l.id, port: 0, folder: site) { [weak self] _ in
        guard let self, let i = self.hostedLinks.firstIndex(where: { $0.id == l.id }) else { return }
        self.hostedLinks[i].snapshotAt = Date()
        self.saveLinks()
      }
    }
    // A stopped static server that never had one: read from its folder, nothing to start.
    for e in history.stopped where e.snapshotAt == nil && !snapshotter.isBusy(e.id) {
      guard let folder = Naming.staticFolder(command: e.command, cwd: e.commandDir),
            FileManager.default.fileExists(atPath: folder + "/index.html") else { continue }
      snapshotter.take(e.id, port: e.port, folder: folder, done: saveSnapshot(e.id))
    }
  }

  private func saveSnapshot(_ id: UUID) -> @MainActor (Snapshotter.Result?) -> Void {
    { [weak self] result in
      guard let self, var e = self.history[id] else { return }
      // Tried, even when it failed, so a broken page isn't loaded again on every scan.
      if let result {
        e.title = result.title
        e.snapshotPath = result.path
      }
      e.snapshotAt = Date()
      self.history[id] = e
      self.save()
    }
  }

  /// Saves within 5 seconds, once however many changes come in.
  func save() {
    guard saveTimer == nil else { return }
    let t = Timer(timeInterval: 5, repeats: false) { [weak self] _ in
      MainActor.assumeIsolated { self?.saveNow() }
    }
    RunLoop.main.add(t, forMode: .common)
    saveTimer = t
  }

  func saveNow() {
    saveTimer?.invalidate()
    saveTimer = nil
    try? history.save(to: historyURL)
    lastSave = Date()
  }

  // MARK: Stop and start

  func restart(_ row: Row) {
    guard let id = row.entryID, row.canRestart else { return }
    if row.group == .running { stop(id, thenStart: true) } else { openPage(id) }
  }

  /// Opens a page: starts it if it's stopped, waits until it has loaded, then shows it in the browser.
  func openPage(_ id: UUID) {
    guard opening.insert(id).inserted else { return }
    if linkedIDs.contains(id) { showWhenLoaded(id) } else { startWithNeeds(id) }
  }

  /// A dev server listens before its first page is ready, so this waits for an answer, at most 45 seconds.
  private func showWhenLoaded(_ id: UUID) {
    guard let e = history[id] else { opening.remove(id); return }
    let url = pageURL(e)
    Task { [weak self] in
      let until = Date() + 45
      while Date() < until {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: max(1, until.timeIntervalSinceNow))
        request.setValue("text/html", forHTTPHeaderField: "Accept")
        if (try? await URLSession.shared.data(for: request)) != nil { break }
        try? await Task.sleep(for: .milliseconds(250))
      }
      guard let self, self.opening.remove(id) != nil else { return }
      // It stopped or crashed in the meantime.
      guard self.linkedIDs.contains(id) else { return }
      self.onLoaded?(url)
    }
  }

  /// Where a page is right now. An API opens on its docs.
  func pageURL(_ e: HistoryEntry) -> URL {
    URL(string: "http://localhost:\(e.port)\(e.snapshotPath ?? "")") ?? URL(string: "http://localhost:\(e.port)")!
  }

  /// Starts what the server needs first, one at a time, then the server.
  func startWithNeeds(_ id: UUID) {
    guard busy[id] == nil, !queued.contains(id) else { return }
    let order = needOrder(id)
    guard order.count > 1 else { start(id); return }
    chains.append(Chain(ids: order, since: Date()))
    advanceChains()
    scanNow()
  }

  /// Moves each chain on: drops servers that are up, waits for one starting, starts the next.
  /// When one it started didn't come up, the rest fail with "Needs <port>".
  private func advanceChains() {
    guard !chains.isEmpty else { return }
    let up = linkedIDs
    var kept: [Chain] = []
    next: for var c in chains {
      while let head = c.ids.first {
        if up.contains(head) || (c.ids.count > 1 && history[head].map({ listening($0.port) }) == true) {
          c.ids.removeFirst()
        } else if busy[head] != nil || startQueue.contains(head) {
          kept.append(c)
          continue next
        } else if c.started.contains(head) {
          let port = history[head]?.port ?? 0
          for id in c.ids.dropFirst() where busy[id] == nil && !up.contains(id) { fail(id, "Needs \(port)") }
          continue next
        } else {
          c.started.insert(head)
          start(head)
        }
      }
    }
    if kept.count != chains.count || zip(kept, chains).contains(where: { $0.ids != $1.ids || $0.started != $1.started }) { chains = kept }
  }

  func stop(_ id: UUID, thenStart: Bool = false) {
    if !thenStart { opening.remove(id) }
    guard busy[id] == nil, linkedIDs.contains(id), let root = history[id]?.root else { return }
    let procs = Scanner.tree(of: root)
    guard !procs.isEmpty else { scanNow(); return }
    Launcher.signal(procs, SIGTERM)
    busy[id] = .stopping(procs: procs, since: Date(), thenStart: thenStart)
    scanNow()
  }

  /// Stops these pages, and calls off the ones still on their way.
  func stop(_ ids: [UUID]) {
    let all = Set(ids)
    startQueue.removeAll(where: all.contains)
    chains.removeAll { $0.ids.last.map(all.contains) ?? true }
    startingAll.subtract(all)
    for id in ids {
      opening.remove(id)
      guard case let .starting(pid, _)? = busy[id] else { stop(id); continue }
      let procs = Proc.info(pid).map { Scanner.tree(of: ProcRef(pid: pid, startMicros: $0.startMicros)) } ?? []
      Launcher.signal(procs, SIGTERM)
      calledOff.insert(id)
      busy[id] = .stopping(procs: procs, since: Date(), thenStart: false)
    }
    scanNow()
  }

  /// Starts every page of a project, two at a time, without opening them in the browser.
  func startAll(_ project: String) {
    let ids = startable(in: project)
    startingAll.formUnion(ids)
    for id in ids { startWithNeeds(id) }
  }

  func forceStop(_ id: UUID) {
    guard case let .stopping(procs, _, thenStart)? = busy[id] else { return }
    var all = Set(Launcher.alive(procs))
    if let root = history[id]?.root { all.formUnion(Scanner.tree(of: root)) }
    Launcher.signal(Array(all), SIGKILL)
    forced.remove(id)
    busy[id] = .stopping(procs: Array(all), since: Date(), thenStart: thenStart)
    scanNow()
  }

  func start(_ id: UUID) {
    guard busy[id] == nil, var e = history[id] else { return }
    if !Naming.isCleanCommand(e.command), !approvedScripts.contains(id) {
      startQueue.removeAll { $0 == id }
      opening.remove(id)
      askAboutScript?(id)
      return
    }
    if startingCount >= Self.startLimit {
      if !startQueue.contains(id) { startQueue.append(id) }
      return
    }
    startQueue.removeAll { $0 == id }
    approvedScripts.remove(id)
    let dir: String
    // Entries saved before `Naming.startDir` hold the folder after the command's own `cd`.
    let commandDir = Naming.startDir(command: e.command, cwd: e.commandDir)
    if isFolder(commandDir) { dir = commandDir }
    else if isFolder(e.projectDir) { dir = e.projectDir }
    else { fail(id, "Folder not found"); return }
    // A script that's gone, like an agent's file in /tmp, would only fail with "Exited with code 2".
    if let script = Naming.scriptPath(command: e.command, cwd: dir), !FileManager.default.fileExists(atPath: script) {
      fail(id, "Script not found: \(Naming.baseName(script))")
      return
    }
    // Its port is taken, so it runs on another one this time. The saved command keeps its own.
    var command = e.command
    var port: UInt16?
    let own = Ports.named(in: command) ?? e.port
    // Another one that's starting may have it, and not be listening yet.
    let given = Set(startingPorts.filter { $0.key != id && busy[$0.key] != nil }.values)
    if own > 0, Launcher.portInUse(own) || given.contains(own) {
      let claimed = Set(history.entries.filter { $0.id != id }.flatMap(\.ports)).union(given)
      guard let free = Ports.free(after: own, avoiding: claimed) else { fail(id, "No free port"); return }
      command = Ports.move(command, from: own, to: free, script: Ports.scripts(for: command, dir: dir))
      port = free
    }

    let log = Launcher.logURL(name: e.name)
    do {
      let pid = try Launcher.spawn(command: command, dir: dir, path: e.path, log: log, port: port)
      e.logPath = log.path
      e.failure = nil
      // Newest of the stopped entries until it links, so pruning can't drop it.
      e.stoppedAt = Date()
      history[id] = e
      spawned[pid] = id
      startedHere[id] = Date()
      startingPorts[id] = port ?? own
      busy[id] = .starting(pid: pid, since: Date())
      watcher.watch(pid) { [weak self] reason in self?.childExited(pid, reason) }
      save()
      scanNow()
    } catch {
      fail(id, "Couldn't start")
    }
  }

  /// Uses another command for a server from now on, like `npm run dev` in place of an agent's script.
  func useCommand(_ id: UUID, _ command: String, in dir: String) {
    guard var e = history[id] else { return }
    e.command = command
    e.commandDir = dir
    e.needs = nil
    history[id] = e
    save()
  }

  /// Runs a saved script once, after the person said so.
  func runScriptOnce(_ id: UUID) {
    approvedScripts.insert(id)
    openPage(id)
  }

  /// Starts the next waiting servers while there's room.
  private func drainStarts() {
    while startingCount < Self.startLimit, let next = startQueue.first {
      startQueue.removeFirst()
      start(next)
    }
  }

  private func childExited(_ pid: pid_t, _ reason: String) {
    guard let id = spawned.removeValue(forKey: pid) else { return }
    if case .starting? = busy[id] { fail(id, reason) }
    drainStarts()
    scanNow()
  }

  /// Moves the entry to the top of Stopped with the reason in red.
  private func fail(_ id: UUID, _ reason: String) {
    busy[id] = nil
    opening.remove(id)
    guard var e = history[id] else { return }
    e.failure = reason
    e.stoppedAt = Date()
    history[id] = e
    save()
  }

  var linkedIDs: Set<UUID> { Set(links.values) }

  private func isFolder(_ path: String) -> Bool {
    var dir: ObjCBool = false
    return FileManager.default.fileExists(atPath: path, isDirectory: &dir) && dir.boolValue
  }

  // MARK: Pointer and keyboard

  struct Target: Equatable {
    var row: String?
    var hot: String?
  }

  /// Pages and projects scroll, so outside their own area they don't count.
  func target(at p: CGPoint) -> Target {
    var t = Target()
    // Under a question, nothing else counts.
    if question != nil {
      for b in [PanelButton.cancel, .confirm] where frames["btn:" + b.rawValue]?.contains(p) == true { t.hot = "btn:" + b.rawValue }
      return t
    }
    let inGrid = frames["clip:grid"]?.contains(p) ?? false, inSide = frames["clip:side"]?.contains(p) ?? false
    for (id, r) in frames where r.contains(p) {
      if id.hasPrefix("log:") || id.hasPrefix("act:") { if inGrid { t.hot = id } }
      else if id.hasPrefix("row:side:") { if inSide { t.row = String(id.dropFirst(4)) } }
      else if id.hasPrefix("row:tab:") { t.row = String(id.dropFirst(4)) }
      else if id.hasPrefix("row:") { if inGrid { t.row = String(id.dropFirst(4)) } }
      else if id.hasPrefix("btn:") || id.hasPrefix("win:") || ["menu", "search", "searchClose"].contains(id) { t.hot = id }
    }
    return t
  }

  /// The pointer really moved. Hover follows it again.
  func pointerMoved(to p: CGPoint?) {
    pointer = p
    staleUnderPointer = false
    if keyboardDriven { keyboardDriven = false }
    hover()
  }

  func hover() {
    guard !staleUnderPointer, !keyboardDriven, menuRow == nil else { return }
    let t = pointer.map(target(at:)) ?? Target()
    if highlight != t.row { highlight = t.row }
    if hot != t.hot { hot = t.hot }
  }

  func framesChanged(_ f: [String: CGRect]) {
    guard f != frames else { return }
    frames = f
    onFrames?()
    guard let p = pointer, !keyboardDriven, !staleUnderPointer, menuRow == nil else { return }
    let t = target(at: p)
    if t.row != highlight {
      staleUnderPointer = true
      highlight = nil
      hot = nil
    } else if t.hot != hot {
      hot = t.hot
    }
  }

  /// Back to a closed panel's state.
  func resetPointer() {
    highlight = nil
    hot = nil
    down = nil
    question = nil
    copied = nil
    place = nil
    hostedPlace = nil
    menuRow = nil
    moreMenuOpen = false
    stopAsking()
    searchPlace = nil
    pointer = nil
    staleUnderPointer = false
    keyboardDriven = false
    searching = false
    query = ""
  }
}
