import Foundation

/// Moves a saved command to another port when its own is taken, so a page opens without anyone thinking about numbers.
public enum Ports {
  private static let flags = [
    #"(?:--port|--listen|--http-port|-p|-l|-P)[ =](?:[\w.]*:)?(\d{2,5})(?!\d)"#, #"\b[A-Z_]*PORT=(\d{2,5})(?!\d)"#, #"http\.server (\d{2,5})(?!\d)"#,
  ]

  /// The port a command names itself: `--port 5173`, `-p 3000`, `PORT=8080` or `http.server 8765`.
  public static func named(in command: String) -> UInt16? {
    for f in flags {
      guard let r = try? NSRegularExpression(pattern: f),
            let m = r.firstMatch(in: command, range: NSRange(command.startIndex..., in: command)),
            let g = Range(m.range(at: 1), in: command), let p = UInt16(command[g]) else { continue }
      return p
    }
    return nil
  }

  /// The command on port `to` instead of `from`. A command that doesn't name its port gets a flag when the tool has one.
  /// Every program is told through PORT too, which many servers read.
  /// - Parameter script: the text of a package.json script, by name.
  public static func move(_ command: String, from: UInt16, to: UInt16, script: (String) -> String? = { _ in nil }) -> String {
    let whole = "(?<![0-9])\(from)(?![0-9])"
    if command.range(of: whole, options: .regularExpression) != nil {
      return command.replacingOccurrences(of: whole, with: "\(to)", options: .regularExpression)
    }
    if let r = command.range(of: "http.server") { return command.replacingCharacters(in: r, with: "http.server \(to)") }
    guard let last = Naming.steps(command).last(where: { !Naming.isSetupStep($0) }) else { return command }
    let words = Naming.shellWords(last).map(Naming.baseName)
    var flag = flag(for: words)
    if flag == nil, let manager = words.first(where: Naming.packageManagers.contains), let i = words.firstIndex(of: manager),
       let name = words[(i + 1)...].first(where: { ["dev", "start", "serve", "preview"].contains($0) }), let text = script(name),
       let f = self.flag(for: Naming.shellWords(text).map(Naming.baseName)) {
      // npm keeps flags for itself unless they follow `--`.
      flag = manager == "npm" && !words.contains("--") ? "-- " + f : f
    }
    guard let flag else { return command }
    let end = redirect(in: command) ?? command.endIndex
    let head = command[..<end].trimmingCharacters(in: .whitespaces)
    return head + " \(flag) \(to)" + (end == command.endIndex ? "" : " " + command[end...])
  }

  private static func flag(for words: [String]) -> String? {
    if words.contains(where: { $0 == "vite" || $0 == "vite.js" }) { return "--port" }
    return words.contains("next") ? "-p" : nil
  }

  /// Where the output of the last step is sent away: ` > file`, ` 2>&1`, ` | tee`.
  private static func redirect(in command: String) -> String.Index? {
    var quote: Character?, i = command.startIndex, found: String.Index?
    while i < command.endIndex {
      let c = command[i]
      if let q = quote { if c == q { quote = nil } }
      else if c == "'" || c == "\"" { quote = c }
      else if c == "&", command[i...].hasPrefix("&&") { found = nil; i = command.index(i, offsetBy: 2); continue }
      else if c == ";" { found = nil }
      else if found == nil, c == ">" || c == "|" {
        // `2>` starts at its number.
        let before = i > command.startIndex ? command.index(before: i) : i
        found = c == ">" && (command[before] == "1" || command[before] == "2" || command[before] == "&") ? before : i
      }
      i = command.index(after: i)
    }
    return found
  }

  /// The first port after `port` that nothing uses and no other page calls its own.
  public static func free(after port: UInt16, avoiding: Set<UInt16> = [], inUse: (UInt16) -> Bool = Launcher.portInUse) -> UInt16? {
    let start = Int(port) + 1
    return (start..<start + 300).lazy.compactMap { UInt16(exactly: $0 > 65000 ? $0 - 60000 + 1024 : $0) }
      .first { $0 >= 1024 && !avoiding.contains($0) && !inUse($0) }
  }

  /// Reads a script from a folder's package.json. `npm --prefix web run dev` reads web's.
  public static func scripts(for command: String, dir: String) -> (String) -> String? {
    var folder = dir
    let words = Naming.shellWords(command)
    if let i = words.firstIndex(where: { ["--prefix", "--dir", "-C", "--cwd"].contains($0) }), i + 1 < words.count {
      folder = words[i + 1].hasPrefix("/") ? words[i + 1] : dir + "/" + words[i + 1]
    }
    let data = FileManager.default.contents(atPath: folder + "/package.json")
    let json = data.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
    let scripts = json?["scripts"] as? [String: String] ?? [:]
    return { scripts[$0] }
  }
}
