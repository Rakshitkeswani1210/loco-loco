import Foundation

/// Turns history into what a person looks for: one page each, named by its title and its project. The same page on another
/// port, or from a copy of its folder, is one page. Jobs, services and deleted folders stay out of the way.
public enum Pages {
  public static let noProject = "No project"

  public struct Page: Equatable, Sendable {
    /// The entry a click opens: the running one, else the one seen last.
    public var main: UUID
    /// The same page from other folders or ports, newest first.
    public var copies: [UUID]
    public var title: String
    public var project: String
    public var root: String?
    /// Not worth a place while browsing. Search still finds it.
    public var hidden: Bool

    public init(main: UUID, copies: [UUID], title: String, project: String, root: String?, hidden: Bool) {
      self.main = main
      self.copies = copies
      self.title = title
      self.project = project
      self.root = root
      self.hidden = hidden
    }
  }

  /// - Parameters:
  ///   - open: entries that run, or are starting. They come first and are never hidden.
  ///   - projectName: the name shown for a project folder.
  ///   - exists: whether a folder is still there.
  public static func build(
    _ entries: [HistoryEntry], open: Set<UUID>, projectName: (String) -> String, exists: (String) -> Bool
  ) -> [Page] {
    let sorted = entries.sorted { a, b in
      let x = open.contains(a.id), y = open.contains(b.id)
      if x != y { return x }
      let p = x ? a.startedAt : a.lastSeenAt, q = x ? b.startedAt : b.lastSeenAt
      return p == q ? a.id.uuidString < b.id.uuidString : p > q
    }
    var out: [Page] = []
    var index: [String: Int] = [:]
    for e in sorted {
      let project = e.projectRoot.map(projectName)
      let title = title(of: e, project: project)
      let hidden = !open.contains(e.id) && !isWorthShowing(e, exists: exists)
      var key = (project ?? "") + "\u{0}" + title.lowercased() + (hidden ? "\u{0}hidden" : "")
      // Agents' scratch folders each have their own plans.
      if project == nil, title == plans { key += e.projectDir }
      // Two open copies are two pages, so each can be seen and stopped.
      if let i = index[key], !open.contains(e.id) { out[i].copies.append(e.id); continue }
      if index[key] == nil { index[key] = out.count }
      out.append(Page(main: e.id, copies: [], title: title, project: project ?? noProject, root: e.projectRoot, hidden: hidden))
    }
    return out
  }

  /// A page you might want to see again: not a job, not a service other pages call, and its folder is still there.
  static func isWorthShowing(_ e: HistoryEntry, exists: (String) -> Bool) -> Bool {
    !isJob(e.command) && !isService(e) && exists(e.projectDir)
  }

  /// It answers with data, or it was asked for a page and had none.
  public static func isService(_ e: HistoryEntry) -> Bool {
    guard let t = e.title else { return e.snapshotAt != nil }
    return t == "JSON API" || t.hasSuffix("Swagger UI") || t.hasSuffix("ReDoc")
  }

  /// Test runs and video renders, which open a page on the way. Unlike `Naming.isTask`, these stay in history.
  static func isJob(_ command: String) -> Bool {
    if Naming.isTaskCommand(command) { return true }
    let words = Naming.shellWords(command)
    if words.contains("--test") || words.first == "timeout" { return true }
    if let run = words.firstIndex(of: "run"), run + 1 < words.count, words[run + 1].hasPrefix("render") { return true }
    return words.contains { $0.hasPrefix("test_") && $0.hasSuffix(".py") || $0.contains("/test_") || $0.hasSuffix("frames.mjs") }
  }

  // MARK: Titles

  static let plans = "Plans"
  /// Titles a tool puts there, which say nothing about the page.
  static let genericTitles: Set<String> = [
    "", "vite app", "vite + react", "vite + react + ts", "react app", "create next app", "document", "untitled", "index", "localhost",
    "home", "new tab", "error", "loading", "loading…", "loading...", "404", "json api",
  ]
  static let genericNames: Set<String> = ["serve", "server", "site", "srv", "work", "app", "web", "src", "index", "main", "deck", "kit", "preview", "client", "frontend"]

  /// What to call a page: its own title without what a tool or its project adds, else its folder.
  public static func title(of e: HistoryEntry, project: String?) -> String {
    var t = (e.title ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    let folder = Naming.baseName(e.projectDir).trimmingCharacters(in: .whitespaces)
    let listing = t.hasPrefix("Directory listing for")
    // A plans folder is named after its project, not after the worktree it sits in.
    if t.hasSuffix(" · plans") || t.isEmpty && folder == "plans" || listing && (folder == "plans" || servesPlans(e.command)) {
      return project.map { $0 + " plans" } ?? plans
    }
    // Clover: "Flow and problems – Localhost – Clover".
    for tool in [" – Clover", " – Pasteup"] where t.hasSuffix(tool) {
      t = String(t.dropLast(tool.count))
      if let cut = t.range(of: " – ", options: .backwards) { t = String(t[..<cut.lowerBound]) }
      return t == "Untitled" ? "Untitled board" : t
    }
    for tool in [" - Swagger UI", " - ReDoc"] where t.hasSuffix(tool) { t = String(t.dropLast(tool.count)) }
    // "Store 7316, ready for Friday — Store 7316 · District visit": the end only says the start again.
    if let cut = t.range(of: " — ") {
      let head = String(t[..<cut.lowerBound]), tail = words(String(t[cut.upperBound...])).joined(separator: " ")
      let start = words(head).prefix(2).joined(separator: " ")
      if !start.isEmpty, tail.contains(start) { t = head }
    }
    if !listing, !genericTitles.contains(t.lowercased()) { return t }
    if genericNames.contains(e.name.lowercased()), let project { return project }
    let name = e.name.trimmingCharacters(in: .whitespaces)
    return name.isEmpty ? folder : name
  }

  private static func servesPlans(_ command: String) -> Bool {
    let words = Naming.shellWords(command)
    guard let i = words.firstIndex(of: "--root"), i + 1 < words.count else { return false }
    return Naming.baseName(words[i + 1]) == "plans"
  }

  private static func words(_ s: String) -> [String] {
    s.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
  }
}
