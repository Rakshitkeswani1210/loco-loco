import Darwin
import Foundation

/// Stops and starts servers. Signals go to exact processes (pid and start time), never to a pid that was reused.
public enum Launcher {
  /// Signals every process that is still the one we saw. Returns the ones that were signalled.
  @discardableResult
  public static func signal(_ procs: [ProcRef], _ sig: Int32) -> [ProcRef] {
    let me = getpid()
    return procs.filter { $0.pid > 1 && $0.pid != me && Proc.isAlive($0.pid, startMicros: $0.startMicros) && kill($0.pid, sig) == 0 }
  }

  public static func alive(_ procs: [ProcRef]) -> [ProcRef] {
    procs.filter { Proc.isAlive($0.pid, startMicros: $0.startMicros) }
  }

  /// True when something accepts connections on the port, over IPv4 or IPv6 loopback.
  /// Catches listeners Loco Loco can't inspect, like other users' processes.
  public static func portInUse(_ port: UInt16) -> Bool {
    accepts(port, v6: false) || accepts(port, v6: true)
  }

  private static func accepts(_ port: UInt16, v6: Bool) -> Bool {
    let fd = socket(v6 ? AF_INET6 : AF_INET, SOCK_STREAM, 0)
    guard fd >= 0 else { return false }
    defer { close(fd) }
    var on: Int32 = 1
    setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
    _ = fcntl(fd, F_SETFL, fcntl(fd, F_GETFL) | O_NONBLOCK)
    var rc: Int32
    if v6 {
      var a = sockaddr_in6()
      a.sin6_len = UInt8(MemoryLayout<sockaddr_in6>.size)
      a.sin6_family = sa_family_t(AF_INET6)
      a.sin6_port = port.bigEndian
      a.sin6_addr = in6addr_loopback
      rc = withUnsafePointer(to: &a) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(fd, $0, socklen_t(MemoryLayout<sockaddr_in6>.size)) } }
    } else {
      var a = sockaddr_in()
      a.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
      a.sin_family = sa_family_t(AF_INET)
      a.sin_port = port.bigEndian
      a.sin_addr.s_addr = UInt32(0x7f00_0001).bigEndian
      rc = withUnsafePointer(to: &a) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) } }
    }
    if rc == 0 { return true }
    guard errno == EINPROGRESS else { return false }
    var pfd = pollfd(fd: fd, events: Int16(POLLOUT), revents: 0)
    guard poll(&pfd, 1, 300) == 1 else { return false }
    var err: Int32 = 0
    var len = socklen_t(MemoryLayout<Int32>.size)
    getsockopt(fd, SOL_SOCKET, SO_ERROR, &err, &len)
    return err == 0
  }

  public static var logFolder: URL {
    FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/Loco Loco")
  }

  public static func logURL(name: String) -> URL {
    let safe = name.map { "/:\\".contains($0) ? "-" : $0 }
    return logFolder.appendingPathComponent(String(safe) + ".log")
  }

  public enum SpawnError: Error { case failed(Int32) }

  /// A server Loco Loco started: its first process, and the launchd job that runs it, when it has one.
  public struct Started: Sendable {
    public let pid: pid_t
    public let job: String?
    /// Set when it ended before it could be watched: "Exited with code 1".
    public var ended: String? = nil
  }

  /// The launchd label prefix of servers Loco Loco starts.
  public static let jobPrefix = "com.rakshit.locoloco.server."
  /// Logs are trimmed to this many bytes, from the end, each time their server starts.
  public static let logLimit = 2 << 20

  /// Runs `command` with zsh from `dir`, with output appended to `log`.
  /// It runs as its own launchd job, named `job`, so macOS counts it apart from Loco Loco and it outlives Loco Loco.
  /// When launchd refuses, it starts as a child in a new session instead. Watch it with `ExitWatcher`.
  public static func spawn(command: String, dir: String, path: String?, log: URL, job: String) throws -> Started {
    try FileManager.default.createDirectory(at: log.deletingLastPathComponent(), withIntermediateDirectories: true)
    trim(log, to: logLimit)
    let stamp = Date().formatted(.dateTime.year().month().day().hour().minute().second())
    let header = "\n[Loco Loco] \(stamp) in \(dir)\n$ \(command)\n\n"
    if let h = FileHandle(forWritingAtPath: log.path) ?? {
      FileManager.default.createFile(atPath: log.path, contents: nil)
      return FileHandle(forWritingAtPath: log.path)
    }() {
      h.seekToEndOfFile()
      h.write(Data(header.utf8))
      try? h.close()
    }

    // The PATH the server first ran with. Without it, a login shell finds Homebrew and friends.
    let argv = path == nil ? ["/bin/zsh", "-l", "-c", command] : ["/bin/zsh", "-c", command]
    let parent = ProcessInfo.processInfo.environment
    var env = ["PATH": path ?? "/usr/bin:/bin:/usr/sbin:/sbin", "SHELL": "/bin/zsh", "LANG": parent["LANG"] ?? "en_US.UTF-8"]
    for k in ["HOME", "USER", "LOGNAME", "TMPDIR"] { if let v = parent[k] { env[k] = v } }
    // Python holds back stdout written to a file, which would leave the log empty while the server runs.
    env["PYTHONUNBUFFERED"] = "1"

    switch launchJob(label: jobPrefix + job, argv: argv, env: env, dir: dir, log: log) {
    case let .running(pid): return Started(pid: pid, job: jobPrefix + job)
    case let .ended(reason): return Started(pid: 0, job: nil, ended: reason)
    case .refused: return Started(pid: try spawnChild(argv: argv, env: env, dir: dir, log: log), job: nil)
    }
  }

  /// Keeps the last `limit` bytes of a log, from the start of a line.
  static func trim(_ log: URL, to limit: Int) {
    guard let size = (try? FileManager.default.attributesOfItem(atPath: log.path))?[.size] as? Int, size > limit,
          let h = FileHandle(forReadingAtPath: log.path) else { return }
    defer { try? h.close() }
    try? h.seek(toOffset: UInt64(size - limit))
    guard var tail = try? h.readToEnd() else { return }
    if let nl = tail.firstIndex(of: 10) { tail = tail[(nl + 1)...] }
    try? (Data("[Loco Loco] Older output trimmed.\n".utf8) + tail).write(to: log, options: .atomic)
  }

  // MARK: launchd

  private static var domain: String { "gui/\(getuid())" }

  enum Launch { case running(pid_t), ended(String), refused }

  /// Loads a one-shot job that runs now and isn't restarted.
  static func launchJob(label: String, argv: [String], env: [String: String], dir: String, log: URL) -> Launch {
    remove(job: label)
    let plist: [String: Any] = [
      "Label": label, "ProgramArguments": argv, "EnvironmentVariables": env, "WorkingDirectory": dir,
      "StandardInPath": "/dev/null", "StandardOutPath": log.path, "StandardErrorPath": log.path,
      "RunAtLoad": true, "KeepAlive": false,
      // Servers that leave a child behind when their shell ends keep running, as they did from a terminal.
      "AbandonProcessGroup": true,
      // The priority a terminal gives what it runs. launchd's default for agents is lower.
      "ProcessType": "Interactive",
    ]
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("Loco Loco jobs")
    try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let file = folder.appendingPathComponent(label + ".plist")
    guard let data = try? PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0),
          (try? data.write(to: file, options: .atomic)) != nil else { return .refused }
    defer { try? FileManager.default.removeItem(at: file) }
    guard launchctl(["bootstrap", domain, file.path]).status == 0 else { return .refused }
    // launchd starts it at once. Its pid shows a moment later.
    for _ in 0..<40 {
      let info = job(label)
      if let pid = info.pid { return .running(pid) }
      if let code = info.exitCode { remove(job: label); return .ended(code) }
      usleep(25_000)
    }
    remove(job: label)
    return .ended("Didn't start")
  }

  public struct JobInfo: Sendable {
    public var pid: pid_t?
    /// "Exited with code 1" or "Stopped by signal 9" once it has ended.
    public var exitCode: String?
  }

  /// What launchd knows about a job. Empty when it isn't loaded.
  public static func job(_ label: String) -> JobInfo {
    let out = launchctl(["print", "\(domain)/\(label)"])
    guard out.status == 0 else { return JobInfo() }
    var info = JobInfo()
    for line in out.text.split(separator: "\n") {
      let t = line.trimmingCharacters(in: .whitespaces)
      if t.hasPrefix("pid = "), let p = pid_t(t.dropFirst(6)) { info.pid = p }
      if t.hasPrefix("last exit code = "), let c = Int(t.dropFirst(17)) { info.exitCode = "Exited with code \(c)" }
      if t.hasPrefix("last terminating signal = ") {
        info.exitCode = "Stopped by " + t.dropFirst(26).split(separator: ":").first.map(String.init)!.lowercased()
      }
    }
    return info
  }

  /// Unloads a job. A process still running in it gets SIGTERM from launchd.
  public static func remove(job label: String) {
    _ = launchctl(["bootout", "\(domain)/\(label)"])
  }

  /// Jobs Loco Loco started that have ended, left from a session that quit while they ran. Running ones stay.
  public static func removeEndedJobs() {
    let out = launchctl(["list"])
    for line in out.text.split(separator: "\n") {
      let cols = line.split(separator: "\t", omittingEmptySubsequences: false)
      guard cols.count == 3, cols[0] == "-", cols[2].hasPrefix(jobPrefix) else { continue }
      remove(job: String(cols[2]))
    }
  }

  private static func launchctl(_ args: [String]) -> (status: Int32, text: String) {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/bin/launchctl")
    p.arguments = args
    let pipe = Pipe()
    p.standardOutput = pipe
    p.standardError = FileHandle.nullDevice
    guard (try? p.run()) != nil else { return (-1, "") }
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    p.waitUntilExit()
    return (p.terminationStatus, String(decoding: data, as: UTF8.self))
  }

  // MARK: Child

  private static func spawnChild(argv: [String], env: [String: String], dir: String, log: URL) throws -> pid_t {
    var actions = posix_spawn_file_actions_t(nil as OpaquePointer?)
    posix_spawn_file_actions_init(&actions)
    defer { posix_spawn_file_actions_destroy(&actions) }
    posix_spawn_file_actions_addopen(&actions, 0, "/dev/null", O_RDONLY, 0)
    posix_spawn_file_actions_addopen(&actions, 1, log.path, O_WRONLY | O_CREAT | O_APPEND, 0o644)
    posix_spawn_file_actions_adddup2(&actions, 1, 2)
    // The non-_np name is only in the macOS 26 SDK (Swift 6.2 and later), so older toolchains still build.
    #if compiler(>=6.2)
    if #available(macOS 26, *) {
      posix_spawn_file_actions_addchdir(&actions, dir)
    } else {
      posix_spawn_file_actions_addchdir_np(&actions, dir)
    }
    #else
    posix_spawn_file_actions_addchdir_np(&actions, dir)
    #endif

    var attr = posix_spawnattr_t(nil as OpaquePointer?)
    posix_spawnattr_init(&attr)
    defer { posix_spawnattr_destroy(&attr) }
    posix_spawnattr_setflags(&attr, Int16(POSIX_SPAWN_SETSID | POSIX_SPAWN_CLOEXEC_DEFAULT | POSIX_SPAWN_SETSIGDEF | POSIX_SPAWN_SETSIGMASK))
    var all = sigset_t(), none = sigset_t()
    sigfillset(&all)
    sigemptyset(&none)
    posix_spawnattr_setsigdefault(&attr, &all)
    posix_spawnattr_setsigmask(&attr, &none)

    let envp = env.map { "\($0.key)=\($0.value)" }
    var pid: pid_t = 0
    let rc = withCStrings(argv) { a in withCStrings(envp) { e in posix_spawn(&pid, "/bin/zsh", &actions, &attr, a, e) } }
    guard rc == 0 else { throw SpawnError.failed(rc) }
    return pid
  }

  private static func withCStrings<R>(_ strings: [String], _ body: (UnsafePointer<UnsafeMutablePointer<CChar>?>) -> R) -> R {
    var ptrs: [UnsafeMutablePointer<CChar>?] = strings.map { strdup($0) }
    ptrs.append(nil)
    defer { ptrs.forEach { free($0) } }
    return ptrs.withUnsafeBufferPointer { body($0.baseAddress!) }
  }

  /// "Exited with code 1" or "Stopped by signal 9" from a wait status.
  public static func describe(waitStatus status: Int32) -> String {
    let sig = status & 0x7f
    return sig == 0 ? "Exited with code \((status >> 8) & 0xff)" : "Stopped by signal \(sig)"
  }
}

/// Reports how a server Loco Loco started ended. A child is reaped; a launchd job is read and unloaded.
@MainActor
public final class ExitWatcher {
  private var sources: [pid_t: DispatchSourceProcess] = [:]

  public init() {}

  /// `exited` gets "Exited with code 1" or "Stopped by signal 9", or nil when that's unknown.
  public func watch(_ started: Launcher.Started, exited: @escaping @MainActor (String?) -> Void) {
    let pid = started.pid
    let source = DispatchSource.makeProcessSource(identifier: pid, eventMask: .exit, queue: .main)
    let end: @MainActor () -> Void = { [weak self] in
      guard let self, let s = self.sources.removeValue(forKey: pid) else { return }
      s.cancel()
      if let job = started.job {
        let code = Launcher.job(job).exitCode
        Launcher.remove(job: job)
        exited(code)
      } else {
        var status: Int32 = 0
        while waitpid(pid, &status, 0) == -1 && errno == EINTR {}
        exited(Launcher.describe(waitStatus: status))
      }
    }
    source.setEventHandler { MainActor.assumeIsolated { end() } }
    sources[pid] = source
    source.resume()
    // One that ended before the source was set up never fires it.
    if started.job != nil {
      if !Proc.isAlive(pid) { end() }
    } else {
      var info = siginfo_t()
      if waitid(P_PID, id_t(pid), &info, WEXITED | WNOHANG | WNOWAIT) == 0, info.si_pid == pid { end() }
    }
  }
}
