import AppKit
import LocoCore
import SwiftUI

/// A borderless panel that takes keyboard focus without activating the app, like a menu.
final class PanelWindow: NSPanel {
  init() {
    super.init(contentRect: .zero, styleMask: [.borderless, .miniaturizable, .nonactivatingPanel], backing: .buffered, defer: true)
    // The Dock shows it over the minimized window.
    title = "Loco Loco"
    isFloatingPanel = true
    backgroundColor = .clear
    isOpaque = false
    hasShadow = true
    hidesOnDeactivate = false
    isReleasedWhenClosed = false
    animationBehavior = .none
    acceptsMouseMovedEvents = true
  }

  /// Hanging from the menu bar, it's over everything, like a menu. Moved, it's a window: over other windows, under
  /// their menus, and in the space where it was opened.
  func act(asWindow: Bool) {
    level = asWindow ? .floating : .popUpMenu
    #if TEST_HOOKS
    wanted = level
    if Self.quiet { level = .normal; ignoresMouseEvents = true }
    #endif
    collectionBehavior = asWindow
      ? [.moveToActiveSpace, .fullScreenAuxiliary, .ignoresCycle] : [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
  }

  #if TEST_HOOKS
  /// Behind every other window, without the keyboard or the mouse, so a test can run while you work.
  static let quiet = ProcessInfo.processInfo.environment["LOCO_QUIET"] != nil
  private(set) var wanted = NSWindow.Level.popUpMenu
  override var canBecomeKey: Bool { !Self.quiet }
  override func makeKeyAndOrderFront(_ sender: Any?) { if Self.quiet { orderBack(sender) } else { super.makeKeyAndOrderFront(sender) } }
  #else
  override var canBecomeKey: Bool { true }
  #endif
  override var canBecomeMain: Bool { false }
}

/// A menu item that runs a closure.
final class ActionItem: NSMenuItem {
  private let handler: () -> Void

  init(_ title: String, symbol: String? = nil, key: String = "", enabled: Bool = true, handler: @escaping () -> Void) {
    self.handler = handler
    super.init(title: title, action: #selector(fire), keyEquivalent: key)
    target = self
    isEnabled = enabled
    if let symbol { image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil) }
  }

  required init(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

  @objc private func fire() { handler() }
}

@MainActor
final class AppController: NSObject, NSWindowDelegate {
  let model: Model
  let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
  let panel = PanelWindow()
  private let hosting: NSHostingView<PanelRoot>
  let input: InputView
  let hotKey = HotKey()
  private(set) lazy var settings = SettingsController(model: model, hotKey: hotKey)
  private var monitor: Any?
  private var transparent: Bool
  /// The screen the shortcut opened the panel in the middle of. Nil when it hangs from the menu bar icon.
  private var centeredOn: NSScreen?
  private var closedAt = Date.distantPast
  private(set) var closing = false
  #if TEST_HOOKS
  private(set) var opened: [String] = []
  #endif
  /// Where you moved the panel: its left and top edges. Nil while it hangs from the menu bar.
  private(set) var movedTo: CGPoint? = {
    guard let p = UserDefaults.standard.array(forKey: AppController.placeKey) as? [Double], p.count == 2 else { return nil }
    return CGPoint(x: p[0], y: p[1])
  }()
  /// The panel is open where you moved it. It stays open while you use other windows.
  private(set) var isMoved = false {
    didSet {
      guard isMoved != oldValue else { return }
      let slide = panel.isVisible && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
      withAnimation(slide ? .easeOut(duration: 0.15) : nil) { model.isWindow = isMoved }
    }
  }
  /// Where the pointer and the panel were when a drag began.
  private var dragFrom: (pointer: CGPoint, origin: CGPoint)?
  private static let placeKey = "panelPlace"
  /// The panel's top edge while it's open. In a full-screen space the menu bar hides once the pointer leaves it,
  /// so the panel keeps the place it opened at instead of following the bar off the screen.
  private var pinnedTop: CGFloat?
  /// Keeps the panel open while an alert is up. Test hooks also hold it open.
  var holdOpen = 0
  /// The app that had focus before an alert activated Loco Loco; it gets focus back when the panel closes.
  private var returnFocusTo: NSRunningApplication?

  private static let cursorID = "com.todesktop.230313mzl4w4u92"
  private let awake = Octopus.menuBarImage(asleep: false)
  private let asleep = Octopus.menuBarImage(asleep: true)

  init(model: Model) {
    self.model = model
    hosting = NSHostingView(rootView: PanelRoot(model: model))
    input = InputView(model: model)
    transparent = model.transparent
    super.init()

    hosting.sizingOptions = []
    let container = NSView()
    for v in [hosting, input] as [NSView] {
      v.frame = container.bounds
      v.autoresizingMask = [.width, .height]
      container.addSubview(v)
    }
    input.content = hosting
    panel.contentView = container
    panel.delegate = self

    if let button = statusItem.button {
      button.font = .monospacedDigitSystemFont(ofSize: NSFont.menuBarFont(ofSize: 0).pointSize, weight: .regular)
      button.target = self
      button.action = #selector(toggle)
      button.sendAction(on: [.leftMouseDown, .rightMouseDown])
    }

    model.perform = { [weak self] in self?.handle($0) }
    model.askAboutScript = { [weak self] id in DispatchQueue.main.async { self?.confirmScript(id) } }
    model.onLoaded = { [weak self] in self?.open($0) }
    input.onDrag = { [weak self] in self?.drag($0, pointer: NSEvent.mouseLocation) }
    model.onFrames = { [weak self] in self?.input.updateToolTips() }
    model.restoreKeys = { [weak self] in
      guard let self else { return }
      self.panel.makeFirstResponder(self.input)
    }
    hotKey.onPress = { [weak self] in self?.toggleCentered() }
    hotKey.register(model.shortcut)
    NSWorkspace.shared.notificationCenter.addObserver(
      forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil, queue: .main
    ) { [weak self] _ in
      MainActor.assumeIsolated { self?.applyAppearance() }
    }
    NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
      MainActor.assumeIsolated { self?.screensChanged() }
    }
    applyAppearance()
    update()
    observe()
  }

  // MARK: Changes

  private func observe() {
    withObservationTracking {
      _ = model.openCount
      _ = model.showCount
      _ = model.appearance
      _ = model.transparent
    } onChange: { [weak self] in
      Task { @MainActor in self?.update(); self?.observe() }
    }
  }

  private func update() {
    let n = model.openCount
    if let button = statusItem.button {
      let shown = model.showCount && n > 0
      // The octopus sleeps when nothing is running.
      button.image = n == 0 ? asleep : awake
      button.title = shown ? "\(n)" : ""
      button.imagePosition = shown ? .imageLeading : .imageOnly
      button.setAccessibilityLabel(n == 1 ? "Loco Loco, 1 page open" : "Loco Loco, \(n) pages open")
    }
    applyAppearance()
    if transparent != model.transparent {
      transparent = model.transparent
      panel.invalidateShadow()
    }
  }

  /// Light or Dark for the panel, menus, alerts and Settings. The menu bar icon follows the menu bar, not this.
  private func applyAppearance() {
    let contrast = NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast
    let name: NSAppearance.Name? = switch model.appearance {
    case .system: nil
    case .light: contrast ? .accessibilityHighContrastAqua : .aqua
    case .dark: contrast ? .accessibilityHighContrastDarkAqua : .darkAqua
    }
    guard NSApp.appearance?.name != name else { return }
    NSApp.appearance = name.flatMap { NSAppearance(named: $0) }
  }

  // MARK: Open and close

  @objc func toggle() {
    if panel.isMiniaturized { restore() }
    else if panel.isVisible && !closing { closeOrBringHere() }
    else if !closing, Date().timeIntervalSince(closedAt) > 0.3 { open(centeredOn: nil) }
  }

  /// A moved panel can be open in another space. Then it comes here instead of closing there.
  private func closeOrBringHere() {
    if isMoved, !panel.isOnActiveSpace { panel.makeKeyAndOrderFront(nil) } else { close() }
  }

  /// The keyboard shortcut: opens the panel where you moved it, else in the middle of the screen with the pointer, or closes it.
  func toggleCentered() {
    if panel.isMiniaturized { restore() }
    else if panel.isVisible && !closing { closeOrBringHere() }
    else if !closing {
      let mouse = NSEvent.mouseLocation
      open(centeredOn: NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main)
    }
  }

  private func open(centeredOn screen: NSScreen?) {
    centeredOn = screen
    model.resetPointer()
    model.isOpen = true
    pinnedTop = nil
    isMoved = movedFrame() != nil
    panel.act(asWindow: isMoved)
    layout()
    panel.alphaValue = 1
    panel.makeKeyAndOrderFront(nil)
    panel.makeFirstResponder(input)
    if !isMoved { hang() }
  }

  /// As a menu: the octopus stays lit, and a click anywhere else closes it.
  private func hang() {
    if centeredOn == nil {
      DispatchQueue.main.async { [weak self] in
        guard let self, self.panel.isVisible, !self.isMoved else { return }
        self.statusItem.button?.highlight(true)
      }
    }
    monitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]) { [weak self] _ in
      MainActor.assumeIsolated {
        // The clicked app takes focus itself.
        self?.returnFocusTo = nil
        self?.close()
      }
    }
  }

  private func unhang() {
    if let monitor { NSEvent.removeMonitor(monitor) }
    monitor = nil
    statusItem.button?.highlight(false)
  }

  /// After a page opened in the browser, or a folder in Finder. A panel you moved stays.
  private func closeUnlessMoved() { if !isMoved { close() } }

  func close() {
    guard holdOpen == 0, panel.isVisible, !closing else { return }
    closing = true
    closedAt = Date()
    unhang()
    dragFrom = nil
    model.isOpen = false
    NSAnimationContext.runAnimationGroup { context in
      context.duration = 0.15
      context.timingFunction = CAMediaTimingFunction(name: .easeOut)
      panel.animator().alphaValue = 0
    } completionHandler: { [weak self] in
      MainActor.assumeIsolated { self?.closed() }
    }
    // macOS holds fades while the display sleeps. The panel closes all the same.
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in self?.closed() }
  }

  private func closed() {
    guard closing else { return }
    panel.orderOut(nil)
    panel.alphaValue = 1
    closing = false
    model.resetPointer()
    // Settings keeps focus when it opened from the panel.
    if NSApp.isActive, !settings.isVisible {
      if let app = returnFocusTo, !app.isTerminated { app.activate() } else { NSApp.deactivate() }
    }
    returnFocusTo = nil
  }

  /// Into the Dock, as it is. Only a panel you moved is a window, so only that one minimizes.
  func minimize() {
    guard isMoved, holdOpen == 0, panel.isVisible, !closing else { return }
    dragFrom = nil
    model.pointer = nil
    model.hover()
    panel.miniaturize(nil)
  }

  /// Out of the Dock, from the octopus or the shortcut. A click in the Dock does the first half by itself.
  private func restore() {
    panel.deminiaturize(nil)
    panel.makeKeyAndOrderFront(nil)
  }

  func windowDidMiniaturize(_ notification: Notification) { model.isOpen = false }

  func windowDidDeminiaturize(_ notification: Notification) {
    guard movedFrame() != nil else {
      // Its screen went away while it was in the Dock.
      panel.orderOut(nil)
      open(centeredOn: nil)
      return
    }
    model.isOpen = true
    layout()
    if !panel.isKeyWindow { panel.makeKeyAndOrderFront(nil) }
  }

  func windowDidResignKey(_ notification: Notification) {
    model.isKey = false
    closeUnlessMoved()
  }

  func windowDidBecomeKey(_ notification: Notification) { model.isKey = true }

  // MARK: Moving

  /// The empty part of the top bar moves the panel. Once moved, it stays open while you use other windows and opens
  /// in the same place, until a double-click on the bar sends it back under the octopus.
  func drag(_ step: InputView.Drag, pointer: CGPoint) {
    switch step {
    case .began: dragFrom = (pointer, panel.frame.origin)
    case .moved:
      guard let from = dragFrom, !closing else { return }
      let dx = pointer.x - from.pointer.x, dy = pointer.y - from.pointer.y
      // A click with a shaky hand isn't a move.
      guard isMoved || hypot(dx, dy) > 3 else { return }
      if !isMoved { isMoved = true; unhang(); panel.act(asWindow: true) }
      panel.setFrameOrigin(NSPoint(x: (from.origin.x + dx).rounded(), y: (from.origin.y + dy).rounded()))
    case .ended:
      let start = dragFrom?.origin
      dragFrom = nil
      guard isMoved, panel.frame.origin != start else { return }
      movedTo = CGPoint(x: panel.frame.minX, y: panel.frame.maxY)
      layout()
      movedTo = CGPoint(x: panel.frame.minX, y: panel.frame.maxY)
      UserDefaults.standard.set([Double(panel.frame.minX), Double(panel.frame.maxY)], forKey: Self.placeKey)
      refreshHover()
    case .sentBack:
      dragFrom = nil
      movedTo = nil
      UserDefaults.standard.removeObject(forKey: Self.placeKey)
      guard isMoved || centeredOn != nil else { return }
      let wasMoved = isMoved
      isMoved = false
      centeredOn = nil
      pinnedTop = nil
      panel.act(asWindow: false)
      layout(animated: !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
      if wasMoved { hang() } else { statusItem.button?.highlight(true) }
      refreshHover()
    }
  }

  /// Where the moved panel goes. Nil when it wasn't moved, or its screen is gone for now.
  private func movedFrame() -> NSRect? {
    guard let movedTo else { return nil }
    let size = NSSize(width: Metrics.width + 2 * Metrics.margin, height: Metrics.height + 2 * Metrics.margin)
    return WindowPlace.fit(NSRect(origin: NSPoint(x: movedTo.x, y: movedTo.y - size.height), size: size), in: NSScreen.screens.map(\.visibleFrame))
  }

  /// A display was added, removed or changed size. One that went away with the panel on it gives it back to the octopus.
  private func screensChanged() {
    guard panel.isVisible, !closing, isMoved else { return }
    if movedFrame() == nil { close() } else { layout() }
  }

  /// Puts the panel where you moved it, else under the status item or in the middle of the screen. It keeps one size.
  private func layout(animated: Bool = false) {
    if isMoved, let frame = movedFrame() { put(frame, animated: animated); return }
    let place: (x: CGFloat, top: CGFloat)
    if let screen = centeredOn { place = centered(on: screen) }
    else if let below = belowStatusItem() { place = below }
    else { return }
    let m = Metrics.margin
    let frame = NSRect(x: place.x - m, y: place.top - Metrics.height - m, width: Metrics.width + 2 * m, height: Metrics.height + 2 * m).integral
    put(frame, animated: animated)
  }

  private func put(_ frame: NSRect, animated: Bool) {
    guard panel.frame != frame else { return }
    panel.setFrame(frame, display: true, animate: animated)
    panel.invalidateShadow()
    DispatchQueue.main.async { [weak self] in self?.panel.invalidateShadow() }
  }

  /// Pinned under the status item.
  private func belowStatusItem() -> (x: CGFloat, top: CGFloat)? {
    guard let button = statusItem.button, let barWindow = button.window,
          let screen = barWindow.screen ?? NSScreen.main else { return nil }
    // A hidden menu bar sits above the screen, so the top never goes higher than a menu bar's height below it.
    let top = pinnedTop ?? min(barWindow.frame.minY, screen.frame.maxY - NSStatusBar.system.thickness) - Metrics.gapBelowMenuBar
    pinnedTop = top
    let buttonRect = barWindow.convertToScreen(button.convert(button.bounds, to: nil))
    var x = min(buttonRect.minX, screen.frame.maxX - Metrics.screenInset - Metrics.width)
    x = max(x, screen.frame.minX + Metrics.screenInset)
    return (x, top)
  }

  /// In the middle of the screen, clear of the menu bar and Dock.
  private func centered(on screen: NSScreen) -> (x: CGFloat, top: CGFloat) {
    let area = screen.visibleFrame.insetBy(dx: Metrics.screenInset, dy: Metrics.screenInset)
    let top = min(area.maxY, (area.midY + Metrics.height / 2).rounded())
    return ((area.midX - Metrics.width / 2).rounded(), top)
  }

  // MARK: Commands

  private func handle(_ command: Command) {
    switch command {
    case .primary(let id): primary(id)
    case let .action(id, action): perform(action, on: id)
    case let .menu(id, point): showContextMenu(for: id, at: point)
    case .button(let b): model.press(b)
    case .more: showMoreMenu()
    case .settings: openSettings()
    case .close: close()
    case .minimize: minimize()
    }
  }

  /// Click or Return. A page opens in the browser, and one that's stopped starts first.
  private func primary(_ id: String) {
    if id.hasPrefix("tab:") { model.setTab(PanelTab(rawValue: String(id.dropFirst(4))) ?? .local); return }
    if id.hasPrefix("side:") { model.pick(id == "side:" ? nil : String(id.dropFirst(5))); return }
    guard let t = model.tile(id) else { return }
    if let link = t.link { if let url = URL(string: link.url) { open(url) }; return }
    guard let row = t.row, !t.busy else { return }
    guard row.group == .running else { model.restart(row); return }
    guard row.server != nil, row.state == .idle else { return }
    open(address(of: row))
  }

  private func address(of row: Row) -> URL {
    row.entryID.flatMap { model.history[$0] }.map(model.pageURL) ?? row.url
  }

  private func perform(_ action: RowAction, on id: String) {
    guard let t = model.tile(id) else { return }
    if action == .copy { copyLink(of: t); return }
    guard let row = t.row else { return }
    switch action {
    case .stop: if row.canStop, let e = row.entryID { model.stop(e) }
    case .restart: model.restart(row)
    case .force: if let e = row.entryID { model.forceStop(e) }
    case .log: showLog(row)
    case .remove: if row.canRemove { model.ask(.remove(id), at: beside(id)) }
    case .copy: break
    }
  }

  /// Where a question about a page or a project goes: just under it, or over it near the bottom.
  private func beside(_ id: String) -> CGPoint {
    let box = Metrics.question, edge: CGFloat = 12
    guard let r = model.frames["row:" + id]?.offsetBy(dx: -Metrics.margin, dy: -Metrics.margin) else { return Metrics.questionAt }
    let x: CGFloat, y: CGFloat
    if id.hasPrefix("side:") { x = r.maxX + 4; y = r.minY }
    else { x = r.minX + 8; y = r.maxY + 4 + box.height > Metrics.height - edge ? r.minY - box.height - 4 : r.maxY + 4 }
    return CGPoint(
      x: min(max(x, edge), Metrics.width - edge - box.width), y: min(max(y, Metrics.barHeight), Metrics.height - edge - box.height))
  }

  private func copyLink(of t: Tile) {
    model.showCopied(t.id)
    if let link = t.link { model.copy([link]); return }
    guard let row = t.row else { return }
    Model.clipboard.clearContents()
    Model.clipboard.setString(address(of: row).absoluteString, forType: .string)
  }

  private func open(_ url: URL) {
    #if TEST_HOOKS
    // Tests read the address instead of opening tabs in your browser.
    if ProcessInfo.processInfo.environment["LOCO_NO_BROWSER"] != nil { opened.append(url.absoluteString); closeUnlessMoved(); return }
    #endif
    NSWorkspace.shared.open(url)
    closeUnlessMoved()
  }

  private func showLog(_ row: Row) {
    guard row.hasLog, let path = row.logPath else { return }
    NSWorkspace.shared.open(URL(fileURLWithPath: path))
    closeUnlessMoved()
  }

  // MARK: Menus

  private func showContextMenu(for id: String, at point: CGPoint?) {
    if id.hasPrefix("side:") { showProjectMenu(for: id, at: point); return }
    guard let t = model.tile(id) else { return }
    if let link = t.link { showLinkMenu(link, id: id, at: point); return }
    guard let row = t.row else { return }
    let isDev = row.entryID != nil
    let folder = URL(fileURLWithPath: row.folder)
    let folderExists = FileManager.default.fileExists(atPath: row.folder)
    let menu = NSMenu()
    menu.autoenablesItems = false

    menu.addItem(ActionItem("Open in browser", enabled: !t.busy) { [weak self] in self?.primary(id) })
    menu.addItem(ActionItem("Copy link") { [weak self] in self?.copyLink(of: t) })
    menu.addItem(.separator())
    menu.addItem(ActionItem("Restart", enabled: row.canRestart && !t.busy) { [weak self] in self?.model.restart(row) })
    if row.state == .force, let e = row.entryID {
      menu.addItem(ActionItem("Force stop") { [weak self] in self?.model.forceStop(e) })
    } else {
      menu.addItem(ActionItem("Stop", enabled: row.canStop) { [weak self] in
        if let e = row.entryID { self?.model.stop(e) }
      })
    }
    if let e = row.entryID.flatMap({ model.history[$0] }), let link = model.hostedLink(for: e), let url = URL(string: link.url) {
      menu.addItem(.separator())
      menu.addItem(ActionItem("Open hosted link") { [weak self] in self?.open(url) })
      menu.addItem(ActionItem("Copy hosted link") { [weak self] in self?.model.copy([link]) })
    }
    menu.addItem(.separator())
    menu.addItem(ActionItem("Show in Finder", enabled: folderExists) { [weak self] in
      NSWorkspace.shared.activateFileViewerSelecting([folder])
      self?.closeUnlessMoved()
    })
    menu.addItem(ActionItem("Open in Terminal", enabled: isDev && folderExists) { [weak self] in
      self?.openFolder(folder, with: "com.apple.Terminal")
    })
    if NSWorkspace.shared.urlForApplication(withBundleIdentifier: Self.cursorID) != nil {
      menu.addItem(ActionItem("Open in Cursor", enabled: isDev && folderExists) { [weak self] in
        self?.openFolder(folder, with: Self.cursorID)
      })
    }
    menu.addItem(ActionItem("Show log", enabled: row.hasLog) { [weak self] in
      self?.showLog(row)
    })
    menu.addItem(.separator())
    if let root = t.root {
      menu.addItem(ActionItem("Rename project…") { [weak self] in self?.renameProject(root: root, name: t.project) })
    }
    if row.entryID != nil {
      menu.addItem(ActionItem(RowAction.remove.title, enabled: row.canRemove) { [weak self] in self?.perform(.remove, on: id) })
    }

    popUp(menu, for: id, at: point)
  }

  private func popUp(_ menu: NSMenu, for id: String, at point: CGPoint?) {
    let at: CGPoint
    if let point { at = point }
    else if let r = model.frames["row:" + id] { at = CGPoint(x: r.minX + 8, y: r.maxY) }
    else { return }
    model.menuRow = id
    model.highlight = id
    model.hot = nil
    menu.popUp(positioning: nil, at: at, in: input)
    model.menuRow = nil
    refreshHover()
  }

  private func showLinkMenu(_ link: HostedLink, id: String, at point: CGPoint?) {
    let menu = NSMenu()
    menu.autoenablesItems = false
    if let url = URL(string: link.url) {
      menu.addItem(ActionItem("Open in browser") { [weak self] in self?.open(url) })
    }
    menu.addItem(ActionItem("Copy link") { [weak self] in self?.perform(.copy, on: id) })
    menu.addItem(ActionItem("Copy name and link") { [weak self] in self?.model.copy([link], named: true) })
    menu.addItem(.separator())
    if let deep = link.fabricLink.flatMap(URL.init(string:)) {
      menu.addItem(ActionItem("Open in Fabric") { [weak self] in self?.open(deep) })
    }
    if let local = model.localEntry(for: link) {
      menu.addItem(ActionItem("Open local page", enabled: !model.opening.contains(local.id)) { [weak self] in
        guard let self else { return }
        if self.model.isUp(local) { self.open(self.model.pageURL(local)) } else { self.model.openPage(local.id) }
      })
    }
    let folder = link.folder.flatMap { FileManager.default.fileExists(atPath: $0) ? URL(fileURLWithPath: $0) : nil }
    menu.addItem(ActionItem("Show in Finder", enabled: folder != nil) { [weak self] in
      if let folder { NSWorkspace.shared.activateFileViewerSelecting([folder]) }
      self?.closeUnlessMoved()
    })
    menu.addItem(.separator())
    menu.addItem(ActionItem("Rename…") { [weak self] in self?.renameLink(link) })
    menu.addItem(ActionItem("Hide") { [weak self] in self?.model.hideLink(link.url) })
    popUp(menu, for: id, at: point)
  }

  private func renameLink(_ link: HostedLink) {
    let field = NSTextField(string: link.title)
    field.frame = NSRect(x: 0, y: 0, width: 228, height: 22)
    if alert("Rename link", info: nil, action: "Rename", destructive: false, field: field) {
      model.renameLink(link.url, to: field.stringValue)
    }
  }

  /// A link on the clipboard is already filled in, and the name comes last, so Return saves it.
  func addLink() {
    let url = NSTextField(string: "")
    url.placeholderString = "https://"
    if let text = NSPasteboard.general.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines),
       text.hasPrefix("http"), !text.contains(" ") { url.stringValue = text }
    let name = NSTextField(string: "")
    name.placeholderString = "Name"
    url.frame = NSRect(x: 0, y: 30, width: 228, height: 22)
    name.frame = NSRect(x: 0, y: 0, width: 228, height: 22)
    let box = NSView(frame: NSRect(x: 0, y: 0, width: 228, height: 52))
    box.addSubview(url)
    box.addSubview(name)
    url.nextKeyView = name
    name.nextKeyView = url
    let a = NSAlert()
    a.messageText = "Add link"
    a.addButton(withTitle: "Add")
    a.addButton(withTitle: "Cancel")
    a.accessoryView = box
    a.layout()
    a.window.initialFirstResponder = url.stringValue.isEmpty ? url : name
    if runAlert(a) == .alertFirstButtonReturn {
      model.addLink(url: url.stringValue, name: name.stringValue)
      model.setTab(.hosted)
    }
  }

  /// Right-click on a project.
  private func showProjectMenu(for id: String, at point: CGPoint?) {
    let name = String(id.dropFirst(5))
    let tiles = model.localTiles.map(\.tile).filter { $0.project == name }
    guard let root = tiles.first?.root else { return }
    let menu = NSMenu()
    menu.autoenablesItems = false
    menu.addItem(ActionItem("Stop all in \(name)…", enabled: tiles.contains(where: \.isStoppable)) { [weak self] in
      guard let self else { return }
      self.model.ask(.stopAll(name), at: self.beside(id))
    })
    menu.addItem(.separator())
    menu.addItem(ActionItem("Rename project…") { [weak self] in self?.renameProject(root: root, name: name) })
    popUp(menu, for: id, at: point)
  }

  /// A saved command that does more than start the server, like an agent's `sed -i … && python3 shots.py`.
  /// Offers the project's own dev command instead. Without one, it shows the script and runs it only on a yes.
  private func confirmScript(_ id: UUID) {
    guard let e = model.history[id] else { return }
    let command = e.command.replacingOccurrences(of: NSHomeDirectory(), with: "~")
    let script = command.count > 400 ? String(command.prefix(400)) + "…" : command
    let suggestion = Naming.suggestedCommand(dir: e.projectDir)
    let folder = Naming.abbreviate(e.projectDir, home: NSHomeDirectory())
    let a = NSAlert()
    a.messageText = "\(e.name) was saved with a script that does more than start it"
    var info = "Restart would run all of it again:\n\n\(script)"
    if let suggestion { info += "\n\nLoco Loco can start it with \(suggestion) in \(folder) instead." }
    a.informativeText = info
    if let suggestion {
      a.addButton(withTitle: "Start with \(suggestion)")
      a.addButton(withTitle: "Cancel")
      a.addButton(withTitle: "Run the script")
    } else {
      a.addButton(withTitle: "Run the script")
      a.addButton(withTitle: "Cancel")
    }
    let response = runAlert(a)
    if let suggestion, response == .alertFirstButtonReturn {
      model.useCommand(id, suggestion, in: e.projectDir)
      model.openPage(id)
    } else if suggestion == nil ? response == .alertFirstButtonReturn : response == .alertThirdButtonReturn {
      model.runScriptOnce(id)
    }
  }

  private func openFolder(_ folder: URL, with bundleID: String) {
    guard let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return }
    NSWorkspace.shared.open([folder], withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration())
    closeUnlessMoved()
  }

  private func showMoreMenu() {
    guard let rect = model.frames["menu"] else { return }
    let menu = NSMenu()
    menu.autoenablesItems = false

    menu.addItem(ActionItem("Stop all…", enabled: !model.stoppable().isEmpty) { [weak self] in
      self?.model.ask(.stopAll(nil), at: CGPoint(x: Metrics.questionAt.x, y: Metrics.barHeight - 4))
    })
    menu.addItem(ActionItem("Clear history…", enabled: model.history.entries.contains { !$0.isRunning }) { [weak self] in
      self?.confirmClearHistory()
    })
    menu.addItem(ActionItem("Add link…") { [weak self] in self?.addLink() })
    menu.addItem(.separator())
    menu.addItem(ActionItem("Settings…", key: ",") { [weak self] in self?.openSettings() })
    menu.addItem(.separator())
    menu.addItem(ActionItem("Quit Loco Loco", key: "q") { NSApp.terminate(nil) })

    // Right-aligned under the ··· button.
    let onScreen = panel.convertToScreen(input.convert(rect, to: nil))
    let at = NSPoint(x: onScreen.maxX - menu.size.width, y: onScreen.minY - 4)
    model.moreMenuOpen = true
    model.hot = "menu"
    menu.popUp(positioning: nil, at: at, in: nil)
    model.moreMenuOpen = false
    refreshHover()
  }

  private func refreshHover() {
    guard panel.isVisible else { return }
    model.pointer = input.currentPointer()
    model.hover()
  }

  /// Closes the panel and brings up Settings, which gives focus back to the app you were in when it closes.
  func openSettings() {
    var app = returnFocusTo
    if !NSApp.isActive, let front = NSWorkspace.shared.frontmostApplication, front != .current { app = front }
    returnFocusTo = nil
    close()
    settings.show(returningFocusTo: app)
  }

  // MARK: Alerts

  private func confirmClearHistory() {
    if alert("Clear history?", info: nil, action: "Clear history") {
      model.clearHistory()
    }
  }

  private func renameProject(root: String, name: String) {
    let field = NSTextField(string: name)
    field.frame = NSRect(x: 0, y: 0, width: 228, height: 22)
    // Folders like "Acme " end in a space, which would read as a double space here.
    let folder = Naming.abbreviate(root, home: NSHomeDirectory()).trimmingCharacters(in: .whitespaces)
    let info = "Every page in \(folder) shows this name."
    if alert("Rename project", info: info, action: "Rename", destructive: false, field: field) {
      model.renameProject(root: root, to: field.stringValue)
    }
  }

  /// Shows an alert above the open panel. Returns true when the action button is chosen.
  private func alert(_ title: String, info: String?, action: String?, destructive: Bool = true, field: NSTextField? = nil) -> Bool {
    let a = NSAlert()
    a.messageText = title
    if let info { a.informativeText = info }
    if let action {
      a.addButton(withTitle: action).hasDestructiveAction = destructive
      a.addButton(withTitle: "Cancel")
    }
    if let field {
      a.accessoryView = field
      a.layout()
      a.window.initialFirstResponder = field
    }
    return runAlert(a) == .alertFirstButtonReturn && action != nil
  }

  /// Runs an alert above the open panel, which stays open behind it, and gives focus back to the panel after.
  private func runAlert(_ a: NSAlert) -> NSApplication.ModalResponse {
    holdOpen += 1
    defer { holdOpen -= 1 }
    panel.level = .floating
    if !NSApp.isActive, let front = NSWorkspace.shared.frontmostApplication, front != .current { returnFocusTo = front }
    NSApp.activate()
    let response = a.runModal()
    panel.act(asWindow: isMoved)
    if panel.isVisible { panel.makeKeyAndOrderFront(nil) }
    return response
  }
}
