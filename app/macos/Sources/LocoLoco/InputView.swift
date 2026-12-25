import AppKit

/// A clear view over the SwiftUI panel that handles the pointer and keyboard the way a menu does.
/// The panel lives in an inactive app's non-activating window, where SwiftUI hover and clicks aren't dependable.
final class InputView: NSView, NSViewToolTipOwner {
  let model: Model
  /// The SwiftUI view underneath. Accessibility asks for it off the main actor's bookkeeping, always on the main thread.
  nonisolated(unsafe) weak var content: NSView?
  /// The empty part of the top bar moves the window. Set by the controller.
  var onDrag: ((Drag) -> Void)?
  enum Drag { case began, moved, ended, sentBack }
  private var dragging = false
  /// The target under the pointer at mouse down: `btn:…`, `win:…`, `log:…`, `act:…`, `row:…`.
  private var pressed: String? { didSet { model.down = pressed.flatMap { $0.hasPrefix("btn:") || $0.hasPrefix("win:") ? $0 : nil } } }

  init(model: Model) {
    self.model = model
    super.init(frame: .zero)
    setAccessibilityElement(false)
  }

  required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

  override var isFlipped: Bool { true }
  override var acceptsFirstResponder: Bool { true }
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
  /// Everything but the search field, which handles its own clicks.
  override func hitTest(_ point: NSPoint) -> NSView? {
    guard frame.contains(point) else { return nil }
    if model.frames["searchField"]?.contains(convert(point, from: superview)) == true { return nil }
    return self
  }

  override func updateTrackingAreas() {
    super.updateTrackingAreas()
    for area in trackingAreas { removeTrackingArea(area) }
    addTrackingArea(NSTrackingArea(
      rect: .zero,
      options: [.activeAlways, .mouseMoved, .mouseEnteredAndExited, .inVisibleRect, .enabledDuringMouseDrag],
      owner: self))
  }

  private func local(_ e: NSEvent) -> CGPoint { convert(e.locationInWindow, from: nil) }

  /// Where the pointer is now, in this view, or nil when it's outside.
  func currentPointer() -> CGPoint? {
    guard let window else { return nil }
    let p = convert(window.convertPoint(fromScreen: NSEvent.mouseLocation), from: nil)
    return bounds.contains(p) ? p : nil
  }

  // MARK: Pointer

  override func mouseMoved(with e: NSEvent) { model.pointerMoved(to: local(e)) }
  override func mouseDragged(with e: NSEvent) {
    if dragging { onDrag?(.moved) } else { model.pointerMoved(to: local(e)) }
  }

  /// Entering can follow a resize under a still pointer, so it doesn't count as a move.
  override func mouseEntered(with e: NSEvent) {
    model.pointer = local(e)
    model.hover()
  }

  override func mouseExited(with e: NSEvent) {
    model.pointer = nil
    model.staleUnderPointer = false
    if !model.keyboardDriven { model.hover() }
  }

  private func targetID(_ t: Model.Target) -> String? { t.hot ?? t.row.map { "row:" + $0 } }

  override func mouseDown(with e: NSEvent) {
    if e.modifierFlags.contains(.control) { rightMouseDown(with: e); return }
    pressed = nil
    dragging = false
    let p = local(e), t = model.target(at: p)
    // A click away from a question takes it back.
    if model.question != nil, t.hot == nil {
      if model.frames["box"]?.contains(p) != true { model.dismissQuestion() }
      return
    }
    if t == Model.Target(), p.y < Metrics.barHeight {
      if e.clickCount == 2 { onDrag?(.sentBack) } else { dragging = true; onDrag?(.began) }
      return
    }
    guard !model.staleUnderPointer else { return }
    if t.hot == "menu" { model.perform(.more); return }
    pressed = targetID(t)
  }

  override func mouseUp(with e: NSEvent) {
    if dragging { dragging = false; onDrag?(.ended); return }
    guard let pressed else { return }
    self.pressed = nil
    guard !model.staleUnderPointer, targetID(model.target(at: local(e))) == pressed else { return }
    activate(pressed)
  }

  override func rightMouseDown(with e: NSEvent) {
    guard !model.staleUnderPointer, let id = model.target(at: local(e)).row, !id.hasPrefix("tab:") else { return }
    model.perform(.menu(id, local(e)))
  }

  /// `btn:<button>`, `log:<page>`, `act:<page>`, or `row:` with a page, `side:<project>` or `tab:<tab>`.
  private func activate(_ target: String) {
    if target == "search" { model.startSearch() }
    else if target == "searchClose" { model.endSearch() }
    else if target == "win:close" { model.perform(.close) }
    else if target == "win:minimize" { model.perform(.minimize) }
    else if target.hasPrefix("btn:"), let b = PanelButton(rawValue: String(target.dropFirst(4))) { model.perform(.button(b)) }
    else if target.hasPrefix("log:") { model.perform(.action(String(target.dropFirst(4)), .log)) }
    else if target.hasPrefix("act:") { act(String(target.dropFirst(4))) }
    else if target.hasPrefix("row:") { model.perform(.primary(String(target.dropFirst(4)))) }
  }

  /// The button on a picture.
  private func act(_ id: String) {
    guard let t = model.tile(id) else { return }
    model.perform(.action(id, t.link != nil || model.copied == id ? .copy : t.row?.state == .force ? .force : .stop))
  }

  override func scrollWheel(with e: NSEvent) {
    guard model.question == nil else { return }
    guard let content, let superview = content.superview else { return }
    let p = superview.convert(e.locationInWindow, from: nil)
    (content.hitTest(p) ?? content).scrollWheel(with: e)
  }

  // MARK: Keyboard

  override func keyDown(with e: NSEvent) {
    if typed(e) { return }
    switch e.keyCode {
    case 53: if model.question != nil { model.dismissQuestion() } else if model.searching { model.endSearch() } else { model.perform(.close) }
    case 123: model.move(dx: -1, dy: 0)
    case 124: model.move(dx: 1, dy: 0)
    case 125: model.move(dx: 0, dy: 1)
    case 126: model.move(dx: 0, dy: -1)
    case 36, 76, 49: model.pressReturn()
    case 48: if !model.searching { model.setTab(model.tab == .local ? .hosted : .local) }
    default: super.keyDown(with: e)
    }
  }

  /// A letter or number opens the search field. With the field open, a key that landed here, after a click on a row,
  /// goes to the field.
  private func typed(_ e: NSEvent) -> Bool {
    let flags = e.modifierFlags.intersection(.deviceIndependentFlagsMask)
    guard flags.isDisjoint(with: [.command, .control]), let text = e.characters, let c = text.unicodeScalars.first else { return false }
    let printable = !CharacterSet.controlCharacters.contains(c) && !(0xE000...0xF8FF).contains(c.value)
    if model.searching {
      if let field = model.searchField, printable || e.keyCode == 51 {
        window?.makeFirstResponder(field)
        field.currentEditor()?.moveToEndOfDocument(nil)
        field.currentEditor()?.keyDown(with: e)
        return true
      }
      // The field isn't there yet: keys typed quicker than it appears.
      if printable { model.setQuery(model.query + text); return true }
      return false
    }
    guard printable, e.keyCode != 49 else { return false }
    model.startSearch(text)
    return true
  }

  /// Text editing keys for the search field, since a menu bar app has no Edit menu to hold them.
  private func editKey(_ e: NSEvent) -> Bool {
    guard model.searching, let editor = window?.firstResponder as? NSTextView else { return false }
    switch e.charactersIgnoringModifiers {
    case "v": editor.paste(nil)
    case "x": editor.cut(nil)
    case "a": editor.selectAll(nil)
    case "c":
      guard editor.selectedRange().length > 0 else { return false }
      editor.copy(nil)
    default: return false
    }
    return true
  }

  override func performKeyEquivalent(with e: NSEvent) -> Bool {
    guard e.type == .keyDown, e.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command else {
      return super.performKeyEquivalent(with: e)
    }
    if editKey(e) { return true }
    let h = model.highlight
    switch (e.keyCode, e.charactersIgnoringModifiers ?? "") {
    case (51, _), (117, _):
      if let t = model.tile(h), let row = t.row { model.perform(.action(t.id, row.group == .stopped ? .remove : .stop)) }
    case (_, "r"): if let t = model.tile(h) { model.perform(.action(t.id, .restart)) }
    case (_, "c"): if let t = model.tile(h) { model.perform(.action(t.id, .copy)) }
    case (_, ","): model.perform(.settings)
    case (_, "q"): NSApp.terminate(nil)
    case (_, "w"): model.perform(.close)
    case (_, "m"): model.perform(.minimize)
    default: return super.performKeyEquivalent(with: e)
    }
    return true
  }

  // MARK: Tooltips

  func updateToolTips() {
    removeAllToolTips()
    for (id, rect) in model.frames where id.hasPrefix("row:") && !id.hasPrefix("row:tab:") {
      addToolTip(rect, owner: self, userData: nil)
    }
  }

  /// The whole name when it's cut off on screen, then the folder.
  func view(_ view: NSView, stringForToolTip tag: NSView.ToolTipTag, point: NSPoint, userData data: UnsafeMutableRawPointer?) -> String {
    let id = model.target(at: point).row ?? ""
    if id.hasPrefix("side:") { return id.count > 20 ? String(id.dropFirst(5)) : "" }
    guard let t = model.tile(id) else { return "" }
    let detail = t.link?.shortURL ?? t.row.map { ($0.folder as NSString).abbreviatingWithTildeInPath }
    return [t.title, detail].compactMap { $0 }.joined(separator: "\n")
  }

  // MARK: Accessibility

  override func accessibilityHitTest(_ point: NSPoint) -> Any? {
    content?.accessibilityHitTest(point)
  }
}
