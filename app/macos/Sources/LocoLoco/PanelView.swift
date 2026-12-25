import AppKit
import LocoCore
import SwiftUI

/// Frames of pages, projects and buttons in the panel, for the input overlay to hit-test.
struct FrameKey: PreferenceKey {
  static let defaultValue: [String: CGRect] = [:]
  static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) {
    value.merge(nextValue()) { $1 }
  }
}

extension View {
  func frameID(_ id: String) -> some View {
    background {
      GeometryReader { g in
        Color.clear.preference(key: FrameKey.self, value: [id: g.frame(in: .named(PanelRoot.space))])
      }
    }
  }

  /// Puts a view at a place in the panel, as on the board.
  fileprivate func at(_ x: CGFloat, _ y: CGFloat) -> some View {
    padding(.leading, x).padding(.top, y).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
  }
}

/// Projects on the left, their pages on the right. The size never changes, whatever it shows.
struct PanelRoot: View {
  static let space = "panel"
  let model: Model

  var body: some View {
    let screen = model.screen
    ZStack(alignment: .topLeading) {
      PanelHeader(model: model)
      Sidebar(model: model, screen: screen).at(Metrics.sideX, Metrics.contentY)
      PageArea(model: model, screen: screen)
      if let heading = screen.heading { Heading(title: heading, screen: screen, model: model) }
      if let popup = model.popup { QuestionBox(popup: popup, model: model).at(model.questionAt.x, model.questionAt.y) }
    }
    .frame(width: Metrics.width, height: Metrics.height, alignment: .topLeading)
    .clipShape(RoundedRectangle(cornerRadius: Metrics.radius, style: .continuous))
    .background { PanelSurface(transparent: model.transparent) }
    .padding(Metrics.margin)
    .coordinateSpace(.named(Self.space))
    .onPreferenceChange(FrameKey.self) { frames in
      MainActor.assumeIsolated { model.framesChanged(frames) }
    }
  }
}

// MARK: Header

/// The octopus, Local and Hosted with their counts, search and the ··· menu. Search takes the place of the tabs.
/// Once you move the panel, close and minimize come first and the rest makes room.
struct PanelHeader: View {
  let model: Model

  var body: some View {
    let room: CGFloat = model.isWindow ? 72 : 0
    ZStack(alignment: .topLeading) {
      if model.isWindow { WindowButtons(model: model).at(7.5, 8).transition(.opacity) }
      Image(nsImage: Self.octopus).renderingMode(.template).foregroundStyle(Palette.label).at(12 + room, 12).accessibilityHidden(true)
      if model.searching {
        HStack(spacing: 6) {
          MagnifierIcon()
          SearchField(model: model).frameID("searchField")
        }
        .padding(.horizontal, 8)
        .frame(width: 672 - room, height: 28)
        .background { RoundedRectangle(cornerRadius: Metrics.rowRadius, style: .continuous).fill(Palette.hover) }
        .at(40 + room, 6)
        button("searchClose", label: "Close search", action: { model.endSearch() }) { CloseIcon() }.at(718, 8)
      } else {
        HStack(spacing: 0) {
          Text(verbatim: "•").font(.system(size: 12)).foregroundStyle(Palette.secondary).frame(width: 22, height: 24).accessibilityHidden(true)
          HStack(spacing: 5) {
            tab(.local, "Local", model.openCount)
            tab(.hosted, "Hosted", model.hostedCount)
          }
        }
        .at(32 + room, 8)
        button("search", label: "Search", action: { model.startSearch() }) { MagnifierIcon() }.at(690, 8)
        button("menu", label: "Options", action: { model.perform(.more) }) { DotsIcon() }.at(716, 8)
      }
    }
  }

  private static let octopus = Octopus.menuBarImage(asleep: false)

  private func button(_ id: String, label: String, action: @escaping () -> Void, @ViewBuilder icon: () -> some View) -> some View {
    let hot = model.hot == id || id == "menu" && model.moreMenuOpen
    return icon()
      .frame(width: 24, height: 24)
      .background { if hot { RoundedRectangle(cornerRadius: Metrics.rowRadius, style: .continuous).fill(Palette.press) } }
      .frameID(id)
      .accessibilityElement()
      .accessibilityLabel(label)
      .accessibilityAddTraits(.isButton)
      .accessibilityAction { action() }
  }

  private func tab(_ t: PanelTab, _ title: String, _ count: Int) -> some View {
    let on = model.tab == t, hot = model.highlight == "tab:" + t.rawValue
    return HStack(spacing: 4) {
      Text(title).fontWeight(on ? .semibold : .regular).foregroundStyle(on ? Palette.label : Palette.secondary)
      Text(verbatim: "\(count)").monospacedDigit().foregroundStyle(Palette.secondary)
    }
    .font(.system(size: 12))
    .padding(.horizontal, 6)
    .frame(height: 24)
    .background { if on || hot { RoundedRectangle(cornerRadius: Metrics.rowRadius, style: .continuous).fill(on ? Palette.hover : Palette.side) } }
    .frameID("row:tab:" + t.rawValue)
    .accessibilityElement(children: .combine)
    .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
    .accessibilityAction { model.perform(.primary("tab:" + t.rawValue)) }
  }
}

/// Close and minimize, as on every Mac window. The third stays gray, since the panel is one size.
/// They're gray while you use another app, and show their signs under the pointer.
struct WindowButtons: View {
  let model: Model

  var body: some View {
    let near = model.hot?.hasPrefix("win:") == true
    // Each fills its share of the row, so the signs don't flicker on the way across.
    HStack(spacing: 0) {
      button("win:close", "Close", .close, near: near, color: Palette.close, sign: Color(hex: 0x7a1510)) { p in
        p.move(to: CGPoint(x: 4.6, y: 4.6)); p.addLine(to: CGPoint(x: 9.4, y: 9.4))
        p.move(to: CGPoint(x: 9.4, y: 4.6)); p.addLine(to: CGPoint(x: 4.6, y: 9.4))
      }
      button("win:minimize", "Minimize", .minimize, near: near, color: Palette.minimize, sign: Color(hex: 0x8a5200)) { p in
        p.move(to: CGPoint(x: 3.8, y: 7)); p.addLine(to: CGPoint(x: 10.2, y: 7))
      }
      dot(Palette.windowOff).frame(width: 23, height: 24).frameID("win:zoom").accessibilityHidden(true)
    }
  }

  private func dot(_ color: Color) -> some View {
    Circle().fill(color).overlay { Circle().strokeBorder(.black.opacity(0.1), lineWidth: 0.5) }.frame(width: 14, height: 14)
  }

  private func button(
    _ id: String, _ label: String, _ command: Command, near: Bool, color: Color, sign: Color, draw: @escaping (inout Path) -> Void
  ) -> some View {
    dot(near || model.isKey ? color : Palette.windowOff)
      .overlay { if near { Path { draw(&$0) }.stroke(sign, style: StrokeStyle(lineWidth: 1.4, lineCap: .round)) } }
      .overlay { if model.down == id, model.hot == id { Circle().fill(.black.opacity(0.18)) } }
      .frame(width: 23, height: 24)
      .frameID(id)
      .accessibilityElement()
      .accessibilityLabel(label)
      .accessibilityAddTraits(.isButton)
      .accessibilityAction { model.perform(command) }
  }
}

/// The search field. A real text field, for the caret, paste and input methods.
/// The arrow keys, Return and Esc go to the panel, so they work as they do among the pages.
struct SearchField: NSViewRepresentable {
  let model: Model

  func makeCoordinator() -> Coordinator { Coordinator(model: model) }

  func makeNSView(context: Context) -> NSTextField {
    let field = NSTextField(string: model.query)
    field.isBordered = false
    field.drawsBackground = false
    field.focusRingType = .none
    field.font = .systemFont(ofSize: 13)
    field.lineBreakMode = .byClipping
    field.cell?.isScrollable = true
    field.cell?.usesSingleLineMode = true
    field.placeholderString = "Search every project"
    field.setAccessibilityLabel("Search every project")
    field.delegate = context.coordinator
    model.searchField = field
    DispatchQueue.main.async {
      field.window?.makeFirstResponder(field)
      field.currentEditor()?.moveToEndOfDocument(nil)
    }
    return field
  }

  func updateNSView(_ field: NSTextField, context: Context) {
    if field.stringValue != model.query { field.stringValue = model.query }
  }

  @MainActor
  final class Coordinator: NSObject, NSTextFieldDelegate {
    let model: Model
    init(model: Model) { self.model = model }

    func controlTextDidChange(_ note: Notification) {
      if let field = note.object as? NSTextField { model.setQuery(field.stringValue) }
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy command: Selector) -> Bool {
      switch command {
      case #selector(NSResponder.moveUp(_:)): model.move(dx: 0, dy: -1)
      case #selector(NSResponder.moveDown(_:)): model.move(dx: 0, dy: 1)
      // Left and Right move the caret, until the arrow keys have gone down to the pages.
      case #selector(NSResponder.moveLeft(_:)) where model.question != nil || model.highlight != nil && model.keyboardDriven: model.move(dx: -1, dy: 0)
      case #selector(NSResponder.moveRight(_:)) where model.question != nil || model.highlight != nil && model.keyboardDriven: model.move(dx: 1, dy: 0)
      case #selector(NSResponder.insertNewline(_:)): model.pressReturn()
      case #selector(NSResponder.cancelOperation(_:)): if model.question != nil { model.dismissQuestion() } else { model.endSearch() }
      case #selector(NSResponder.insertTab(_:)), #selector(NSResponder.insertBacktab(_:)): break
      default: return false
      }
      return true
    }
  }
}

// MARK: Projects

struct Sidebar: View {
  let model: Model
  let screen: Screen

  var body: some View {
    FadingScroll(clip: "clip:side", fade: 82, scrollTo: model.keyboardDriven && onSide ? model.highlight : screen.picked.map { "side:" + $0 }) {
      VStack(spacing: 0) {
        ForEach(screen.sides) { SideRow(side: $0, picked: isPicked($0), model: model) }
      }
      .padding(8)
    }
    .frame(width: Metrics.sideWidth, height: Metrics.contentHeight, alignment: .top)
    .background(Palette.side)
    .clipShape(RoundedRectangle(cornerRadius: Metrics.radius, style: .continuous))
    .opacity(screen.sides.isEmpty ? 0 : 1)
  }

  private var onSide: Bool { model.highlight?.hasPrefix("side:") == true }

  /// While searching, only a project is ever marked.
  private func isPicked(_ s: Screen.Side) -> Bool {
    s.project == screen.picked && (s.project != nil || !model.isSearching)
  }
}

struct SideRow: View {
  let side: Screen.Side
  let picked: Bool
  let model: Model

  var body: some View {
    HStack(spacing: 6) {
      Text(side.title)
        .font(.system(size: 13, weight: picked ? .semibold : .regular))
        .foregroundStyle(Palette.label)
        .lineLimit(1)
        .truncationMode(.tail)
        .frame(maxWidth: .infinity, alignment: .leading)
      if side.open { Circle().fill(Palette.green).frame(width: 6, height: 6) }
    }
    .padding(.horizontal, 10)
    .frame(height: Metrics.sideRow)
    .background {
      if picked || model.highlight == side.id { RoundedRectangle(cornerRadius: Metrics.rowRadius, style: .continuous).fill(Palette.hover) }
    }
    .frameID("row:" + side.id)
    .id(side.id)
    .accessibilityElement()
    .accessibilityLabel(side.open ? "\(side.title), open" : side.title)
    .accessibilityAddTraits(picked ? [.isButton, .isSelected] : .isButton)
    .accessibilityAction { model.perform(.primary(side.id)) }
  }
}

// MARK: Pages

struct PageArea: View {
  let model: Model
  let screen: Screen

  var body: some View {
    let y = screen.heading == nil ? Metrics.contentY : Metrics.headedY
    switch screen.body {
    case let .grid(tiles, under): grid(tiles, under: under, y: y)
    case .choose(let tiles): grid(tiles, under: .date, y: y)
    case let .found(tile, others, why): FoundPage(tile: tile, others: others, why: why, model: model)
    case let .empty(art, title, text, buttons):
      EmptyPage(art: art, title: title, text: text, buttons: buttons, model: model)
    }
    if let footer = screen.footer {
      Rectangle().fill(Palette.line).frame(width: 544, height: 1).at(196, Metrics.footerY)
      Text("Not here?").font(.system(size: 13)).foregroundStyle(Palette.secondary).frame(height: 18).at(196, 503)
      Pill(button: footer, filled: false, model: model)
        .frame(width: 544, alignment: .trailing)
        .at(196, 497)
    }
  }

  private func grid(_ tiles: [Tile], under: Screen.Under, y: CGFloat) -> some View {
    let bottom = screen.footer == nil ? Metrics.height : Metrics.footerY
    return FadingScroll(clip: "clip:grid", fade: 64, scrollTo: model.keyboardDriven ? model.highlight : nil) {
      LazyVGrid(columns: Array(repeating: GridItem(.fixed(Metrics.cellWidth), spacing: 4), count: Screen.columns), alignment: .leading, spacing: 0) {
        ForEach(tiles) { TileView(tile: $0, under: under, model: model) }
      }
      .padding(.bottom, 8)
    }
    .id(screen.picked ?? "")
    .frame(width: Metrics.gridWidth, height: bottom - y, alignment: .top)
    .at(188, y)
  }
}

/// The place's name, with Start all and Stop all across from it.
struct Heading: View {
  let title: String
  let screen: Screen
  let model: Model

  var body: some View {
    // Counted from the right: Stop all, then Start all.
    let spots = Array(zip(screen.actions, screen.actions.indices.map { 716 - 28 * CGFloat(screen.actions.count - 1 - $0) }))
    let end = (spots.first?.1 ?? 748) - 8
    ZStack(alignment: .topLeading) {
      HStack(spacing: 16) {
        Text(title)
          .font(.system(size: 20, weight: .medium)).tracking(-0.4).foregroundStyle(Palette.label)
          .lineLimit(1).truncationMode(.tail)
          .frame(maxWidth: .infinity, alignment: .leading)
          .accessibilityAddTraits(.isHeader)
        if let progress = screen.progress {
          Text(progress).font(.system(size: 12)).monospacedDigit().foregroundStyle(Palette.secondary).fixedSize()
        }
      }
      .frame(width: end - 196, height: 24)
      .at(196, Metrics.headingY)
      ForEach(spots, id: \.0) { button, x in
        icon(button).at(x, Metrics.headingY)
        if model.hot == "btn:" + button.rawValue, model.question == nil {
          Text(Self.name(button)).font(.system(size: 12)).foregroundStyle(Palette.label)
            .frame(width: 68, height: 24)
            .background { Raised(shape: RoundedRectangle(cornerRadius: 6, style: .continuous), shadow: 0.12, blur: 6, down: 2) }
            .accessibilityHidden(true)
            .at(x + 24 - 68, 79)
        }
      }
    }
  }

  private static func name(_ b: PanelButton) -> String { b == .startAll ? "Start all" : "Stop all" }

  private func icon(_ button: PanelButton) -> some View {
    let id = "btn:" + button.rawValue
    let asked = switch model.question {
    case .stopAll(screen.picked)?: button == .stopAll && model.questionAt == Metrics.questionAt
    case .startAll?: button == .startAll
    default: false
    }
    let shape = RoundedRectangle(cornerRadius: 6, style: .continuous)
    return Glyph.image(button == .startAll ? .start : .stop, size: 16).foregroundStyle(Palette.label)
      .frame(width: 24, height: 24)
      .background { shape.fill(model.hot == id || asked ? Palette.wash : Palette.raised) }
      .overlay { shape.strokeBorder(Palette.pillEdge, lineWidth: 1) }
      .overlay { if model.highlight == id { RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Palette.focus, lineWidth: 2).padding(-3) } }
      .frameID(id)
      .accessibilityElement()
      .accessibilityLabel(Self.name(button))
      .accessibilityAddTraits(.isButton)
      .accessibilityAction { model.perform(.button(button)) }
  }
}

/// A small box over the pages with a question and its two answers. The pointer and the keys reach nothing else.
struct QuestionBox: View {
  let popup: Popup
  let model: Model

  var body: some View {
    ZStack(alignment: .topLeading) {
      Text(popup.title).font(.system(size: 13, weight: .semibold)).foregroundStyle(Palette.label)
        .lineLimit(1).truncationMode(.middle).frame(width: 208, height: 18, alignment: .leading).at(16, 12)
      Text(popup.text).font(.system(size: 12)).foregroundStyle(Palette.secondary).frame(height: 16).at(16, 32)
      answer(.cancel, "Cancel").at(72, 64)
      answer(.confirm, popup.action).at(152, 64)
    }
    .frame(width: Metrics.question.width, height: Metrics.question.height)
    .background { Raised(shape: RoundedRectangle(cornerRadius: 12, style: .continuous), shadow: 0.18, blur: 24, down: 8) }
    .frameID("box")
    .accessibilityElement(children: .contain)
    .accessibilityAddTraits(.isModal)
  }

  private func answer(_ button: PanelButton, _ title: String) -> some View {
    let id = "btn:" + button.rawValue, yes = button == .confirm, over = model.hot == id
    return Text(title)
      .font(.system(size: 13, weight: yes ? .medium : .regular))
      .foregroundStyle(yes ? Palette.onAction : Palette.label)
      .frame(width: 72, height: 28)
      .background { Capsule().fill(yes ? Palette.action : Palette.wash) }
      .overlay { if over, !yes { Capsule().fill(Palette.hover) } }
      .opacity(over && yes ? 0.86 : 1)
      .overlay { if model.highlight == id { Capsule().strokeBorder(Palette.focus, lineWidth: 2).padding(-3) } }
      .frameID(id)
      .accessibilityElement()
      .accessibilityLabel(title)
      .accessibilityAddTraits(.isButton)
      .accessibilityAction { model.perform(.button(button)) }
  }
}

/// The surface of what floats over the pages.
private struct Raised<S: InsettableShape>: View {
  let shape: S
  let shadow: Double
  let blur: CGFloat
  let down: CGFloat
  var fill = Palette.raised

  var body: some View {
    // Half the blur of the board's CSS shadow, which is measured across both sides of the edge.
    shape.fill(fill)
      .shadow(color: .black.opacity(shadow), radius: blur / 2, y: down)
      .overlay { shape.strokeBorder(Palette.raisedEdge, lineWidth: 1) }
  }
}

/// The button on a page's picture while it's pointed at: Stop for an open page, Copy link for a hosted one.
private struct PicturePill: View {
  let title: String
  let width: CGFloat
  let glyph: Glyph
  let hot: Bool

  var body: some View {
    HStack(spacing: 4) {
      Glyph.image(glyph, size: 14).foregroundStyle(glyph == .check ? Palette.green : Palette.label)
      Text(title).font(.system(size: 12, weight: .medium)).foregroundStyle(Palette.label).fixedSize()
    }
    .frame(width: width, height: 24)
    .background { Raised(shape: Capsule(), shadow: 0.12, blur: 6, down: 2, fill: hot ? Palette.wash : Palette.raised) }
  }
}

/// A page: its picture, its name, and its project or date. Something went wrong with it: that instead, in red.
struct TileView: View {
  let tile: Tile
  let under: Screen.Under
  let model: Model

  /// Lit under the pointer, and while it's on its way because you asked for it. Start all lights none.
  private var active: Bool {
    model.highlight == tile.id || tile.work == .opening || tile.work == .stopping || model.question == .remove(tile.id)
      || tile.problem != nil && model.hot == "log:" + tile.id
  }

  /// What the button on the picture does now. A page that didn't stop when asked can be forced to.
  private var action: (title: String, width: CGFloat, glyph: Glyph, does: RowAction)? {
    if model.copied == tile.id { return ("Copied", 76, .check, .copy) }
    if tile.link != nil { return ("Copy link", 88, .link, .copy) }
    guard tile.work == nil, let row = tile.row else { return nil }
    return row.canStop ? ("Stop", 60, .stop, .stop) : row.state == .force ? ("Force stop", 96, .stop, .force) : nil
  }

  var body: some View {
    let two = under != .nothing || tile.problem != nil || tile.work == .stopping, action = action
    VStack(alignment: .leading, spacing: 0) {
      Picture(ref: tile.picture, width: Metrics.picture.width, height: Metrics.picture.height, radius: Metrics.rowRadius)
        .overlay(alignment: .bottomLeading) {
          if let action, model.highlight == tile.id || model.copied == tile.id {
            PicturePill(title: action.title, width: action.width, glyph: action.glyph, hot: model.hot == "act:" + tile.id)
              .frameID("act:" + tile.id)
              .padding(8)
          }
        }
      HStack(spacing: 6) {
        if tile.busy { Spinner().frame(width: 14, height: 14) }
        // Inside a project, which pages are open. Open now needs no dots: they all are.
        else if under == .nothing, tile.isOpen, tile.work == nil, tile.row?.entryID != nil {
          Circle().fill(Palette.green).frame(width: 6, height: 6)
        }
        Text(tile.title)
          .font(.system(size: 13))
          .tracking(-0.13)
          .foregroundStyle(tile.work == .waiting ? Palette.waiting : Palette.label)
          .lineLimit(1)
          .truncationMode(.tail)
      }
      .frame(height: 18)
      .padding(.top, 4)
      if two { second.font(.system(size: 12)).lineLimit(1).frame(height: 16) }
    }
    .frame(width: Metrics.picture.width, alignment: .leading)
    .padding(.horizontal, 8)
    .padding(.top, 8)
    .frame(height: two ? 158 : 146, alignment: .top)
    .background { if active { RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Palette.hover) } }
    .frameID("row:" + tile.id)
    // One line of text or two, every row of a screen is as tall as the next.
    .frame(height: under == .nothing ? 152 : 168, alignment: .top)
    .zIndex(active ? 1 : 0)
    .id(tile.id)
    .accessibilityElement()
    .accessibilityLabel([tile.title, tile.project, status].compactMap { $0 }.joined(separator: ", "))
    .accessibilityAddTraits(.isButton)
    .accessibilityAction { model.perform(.primary(tile.id)) }
    .accessibilityAction(named: "Show menu") { model.perform(.menu(tile.id, nil)) }
    .accessibilityActions {
      if let action { Button(action.does.title) { model.perform(.action(tile.id, action.does)) } }
    }
  }

  private var status: String? {
    switch tile.work {
    case .opening?: "opening"
    case .starting?: "starting"
    case .waiting?: "waiting to start"
    case .stopping?: "stopping"
    case nil: tile.isOpen ? "open" : tile.problem?.text
    }
  }

  @ViewBuilder
  private var second: some View {
    if tile.work == .stopping {
      Text("Stopping").foregroundStyle(Palette.secondary)
    } else if let p = tile.problem {
      HStack(spacing: 8) {
        Text(p.text).foregroundStyle(Palette.red).frame(maxWidth: .infinity, alignment: .leading)
        if p.hasLog {
          Text("Show log").underline().foregroundStyle(Palette.label).fixedSize().frameID("log:" + tile.id)
        }
      }
    } else {
      Text(under == .date ? TimeText.day(tile.date) : tile.project).foregroundStyle(Palette.quiet)
    }
  }
}

/// A page's picture, or a small icon that says why there is none.
struct Picture: View {
  let ref: PictureRef
  let width: CGFloat
  let height: CGFloat
  let radius: CGFloat
  @Environment(\.colorScheme) private var scheme

  var body: some View {
    let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
    let found = SnapshotImages.first(of: ref)
    ZStack {
      if let image = found.image {
        Image(nsImage: image).resizable().interpolation(.high).aspectRatio(contentMode: .fill)
          .frame(width: width, height: height, alignment: .top)
      } else {
        Palette.tile
        Image(nsImage: (found.blank && ref.icon == .noPicture ? .blank : ref.icon).image(dark: scheme == .dark))
      }
    }
    .frame(width: width, height: height)
    .clipShape(shape)
    .overlay(shape.strokeBorder(Palette.tileEdge, lineWidth: 1))
    .accessibilityHidden(true)
  }
}

/// The page Copilot is sure about, large, while it opens. What else it might be sits below.
struct FoundPage: View {
  let tile: Tile
  let others: [Tile]
  let why: String
  let model: Model

  var body: some View {
    ZStack(alignment: .topLeading) {
      Color.clear.frameID("clip:grid")
      Picture(ref: tile.picture, width: 304, height: 190, radius: 8)
        .padding(8)
        .background { if model.highlight == tile.id { RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Palette.hover) } }
        .frameID("row:" + tile.id)
        .accessibilityElement()
        .accessibilityLabel(tile.title)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { model.perform(.primary(tile.id)) }
        .at(188, 40)
      VStack(alignment: .leading, spacing: 8) {
        Text(tile.title).font(.system(size: 16, weight: .semibold)).lineLimit(2).lineSpacing(3)
        if !why.isEmpty { Text(why).font(.system(size: 13)).lineSpacing(2).lineLimit(4) }
        if tile.busy {
          HStack(spacing: 6) {
            Spinner()
            Text("Opening").font(.system(size: 13)).foregroundStyle(Palette.secondary)
          }
          .padding(.top, 2)
        } else if let p = tile.problem {
          Text(p.text).font(.system(size: 13)).foregroundStyle(Palette.red).padding(.top, 2)
        }
      }
      .foregroundStyle(Palette.label)
      .frame(width: 210, alignment: .leading)
      .at(520, 51)
      if !others.isEmpty {
        Text("Not this one?").font(.system(size: 12, weight: .semibold)).foregroundStyle(Palette.secondary).frame(height: 16).at(196, 262)
        HStack(alignment: .top, spacing: 4) {
          ForEach(others) { TileView(tile: $0, under: .project, model: model) }
        }
        .at(188, 280)
      }
    }
  }
}

/// Nothing to show: the octopus, one line, and a way on.
struct EmptyPage: View {
  let art: Art
  let title: String
  let text: String?
  let buttons: [PanelButton]
  let model: Model

  var body: some View {
    // With no projects beside it, it sits in the middle of the panel. With no button, a little lower.
    let x: CGFloat = art == .nothingHosted ? 100 : 188, down: CGFloat = buttons.isEmpty ? 20 : 0
    ZStack(alignment: .topLeading) {
      OctopusArt(art: art).accessibilityHidden(true).frame(width: 552).at(x, 172 + down)
      Text(title).font(.system(size: 13, weight: .semibold)).foregroundStyle(Palette.label)
        .frame(width: 552, height: 18).at(x, (text == nil ? 332 : 330) + down)
      if let text {
        Text(text).font(.system(size: 13)).lineSpacing(4).multilineTextAlignment(.center).foregroundStyle(Palette.secondary)
          .fixedSize(horizontal: false, vertical: true)
          .frame(width: 320).at(304, 358)
      }
      HStack(spacing: 8) {
        ForEach(buttons, id: \.self) { Pill(button: $0, filled: [.ask, .allow, .tryAgain].contains($0), model: model) }
      }
      .frame(width: 552)
      .at(188, text == nil ? 363 : 412)
    }
  }
}

// MARK: Buttons

/// The button from the board: black with a soft light under it, or a plain outline.
struct Pill: View {
  let button: PanelButton
  let filled: Bool
  let model: Model
  @Environment(\.accessibilityReduceMotion) private var still

  private var title: String {
    switch button {
    case .ask, .allow: "Ask Copilot"
    case .notNow: "Not now"
    case .stopAsking: "Stop"
    case .tryAgain: "Try again"
    case .otherWords: "Try other words"
    // These have their own shapes.
    case .startAll, .stopAll, .cancel, .confirm: ""
    }
  }

  private var width: CGFloat {
    switch button {
    case .ask, .allow: 106
    case .notNow: 94
    case .stopAsking, .tryAgain: 92
    case .otherWords: 134
    case .startAll, .stopAll, .cancel, .confirm: 0
    }
  }

  var body: some View {
    let id = "btn:" + button.rawValue
    let over = model.hot == id, down = over && model.down == id, focused = model.highlight == id
    Text(title)
      .font(.system(size: 14))
      .foregroundStyle(filled ? Color.white : Palette.label)
      .frame(width: width, height: 30)
      .background { if filled { dark(over: over, down: down) } else { light(over: over, down: down) } }
      .overlay {
        if focused { Capsule().strokeBorder(Palette.focus, lineWidth: 2).padding(-4) }
      }
      .animation(still ? nil : .easeOut(duration: 0.15), value: over)
      .fixedSize()
      .frameID(id)
      .accessibilityElement()
      .accessibilityLabel(title)
      .accessibilityAddTraits(.isButton)
      .accessibilityAction { model.perform(.button(button)) }
  }

  private func dark(over: Bool, down: Bool) -> some View {
    let top = down ? 0x161616 : over ? 0x4A4A4A : 0x3A3A3A, bottom = down ? 0x161616 : over ? 0x262626 : 0x1A1A1A
    return Capsule()
      .fill(LinearGradient(colors: [Color(hex: top), Color(hex: bottom)], startPoint: .top, endPoint: .bottom))
      .overlay {
        Capsule().strokeBorder(LinearGradient(colors: [.white.opacity(down ? 0 : 0.18), .clear], startPoint: .top, endPoint: .center), lineWidth: 1)
      }
      .background(alignment: .top) {
        Capsule()
          .fill(LinearGradient(stops: [
            .init(color: Color(hex: 0x4FB6CF), location: 0), .init(color: Color(hex: 0x8FD0A8), location: 0.35),
            .init(color: Color(hex: 0xF7C76B), location: 0.68), .init(color: Color(hex: 0xF2876B), location: 1),
          ], startPoint: .leading, endPoint: .trailing))
          .frame(height: 22)
          .padding(.horizontal, down ? 14 : 8)
          .blur(radius: 8)
          .offset(y: down ? 11 : 14)
          .opacity(down ? 0.5 : over ? 1 : 0.85)
      }
  }

  private func light(over: Bool, down: Bool) -> some View {
    Capsule().fill(Palette.surface)
      .overlay { if over { Capsule().fill(down ? Palette.press : Palette.hover) } }
      .overlay { Capsule().strokeBorder(Palette.pillEdge, lineWidth: 1) }
  }
}

// MARK: Pieces

private struct EndKey: PreferenceKey {
  static let defaultValue: CGFloat = 0
  static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

/// Scrolls when it has to. What runs on past the bottom fades out, and at the end nothing does.
struct FadingScroll<Content: View>: View {
  let clip: String
  let fade: CGFloat
  /// The item the arrow keys are on.
  let scrollTo: String?
  @ViewBuilder let content: Content
  @State private var more = false

  var body: some View {
    GeometryReader { outer in
      ScrollViewReader { proxy in
        ScrollView(.vertical) {
          content
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .background {
              GeometryReader { g in Color.clear.preference(key: EndKey.self, value: g.frame(in: .named(clip)).maxY) }
            }
        }
        .scrollIndicators(.never)
        .coordinateSpace(.named(clip))
        .onPreferenceChange(EndKey.self) { end in
          MainActor.assumeIsolated { let m = end > outer.size.height + 8; if m != more { more = m } }
        }
        .onChange(of: scrollTo) { _, id in if let id { proxy.scrollTo(id) } }
      }
      .mask {
        VStack(spacing: 0) {
          Color.black
          LinearGradient(colors: [.black, .black.opacity(more ? 0 : 1)], startPoint: .top, endPoint: .bottom).frame(height: fade)
        }
      }
    }
    .frameID(clip)
  }
}

/// The panel's surface: solid with two hairlines, or glass when Transparent background is on.
struct PanelSurface: View {
  let transparent: Bool

  var body: some View {
    let shape = RoundedRectangle(cornerRadius: Metrics.radius, style: .continuous)
    if transparent {
      PanelMaterial()
        .overlay {
          // Glass draws its own edge.
          if !PanelMaterial.isGlass {
            shape.strokeBorder(Palette.innerRing, lineWidth: 0.5)
              .background(
                RoundedRectangle(cornerRadius: Metrics.radius + 0.5, style: .continuous)
                  .strokeBorder(Palette.outerRing, lineWidth: 0.5)
                  .padding(-0.5))
          }
        }
    } else {
      shape.fill(Palette.surface)
        .overlay(shape.strokeBorder(Palette.innerRing, lineWidth: 0.5))
        .background(
          RoundedRectangle(cornerRadius: Metrics.radius + 0.5, style: .continuous)
            .fill(Palette.outerRing)
            .padding(-0.5))
    }
  }
}

/// The board's icons, on its 16-point grid at 14 points.
struct MagnifierIcon: View {
  var body: some View {
    Path { p in
      p.addEllipse(in: CGRect(x: 2.5, y: 2.5, width: 9, height: 9))
      p.move(to: CGPoint(x: 10.4, y: 10.4))
      p.addLine(to: CGPoint(x: 13.5, y: 13.5))
    }
    .icon()
  }
}

struct CloseIcon: View {
  var body: some View {
    Path { p in
      p.move(to: CGPoint(x: 3.5, y: 3.5)); p.addLine(to: CGPoint(x: 12.5, y: 12.5))
      p.move(to: CGPoint(x: 12.5, y: 3.5)); p.addLine(to: CGPoint(x: 3.5, y: 12.5))
    }
    .icon()
  }
}

struct DotsIcon: View {
  var body: some View {
    HStack(spacing: 2.36) { ForEach(0..<3, id: \.self) { _ in Circle().frame(width: 2.45, height: 2.45) } }
      .foregroundStyle(Palette.secondary)
      .frame(width: 14, height: 14)
  }
}

private extension Path {
  func icon() -> some View {
    applying(CGAffineTransform(scaleX: 14 / 16, y: 14 / 16))
      .stroke(Palette.secondary, style: StrokeStyle(lineWidth: 1.4, lineCap: .round, lineJoin: .round))
      .frame(width: 14, height: 14)
  }
}

/// The solid icons of the buttons on pages and beside the heading, as drawn on the board, on its 16-point grid.
@MainActor
enum Glyph: String {
  case start, stop, link, check

  static func image(_ g: Glyph, size: CGFloat) -> some View {
    Image(nsImage: g.drawn).resizable().renderingMode(.template).interpolation(.high).frame(width: size, height: size).accessibilityHidden(true)
  }

  private var drawn: NSImage {
    if let hit = Self.cache[self] { return hit }
    let svg = ##"<svg xmlns="http://www.w3.org/2000/svg" width="16" height="16" viewBox="0 0 16 16" fill="none">\##(shape)</svg>"##
    let image = NSImage(data: Data(svg.utf8)) ?? NSImage(size: NSSize(width: 16, height: 16))
    image.isTemplate = true
    Self.cache[self] = image
    return image
  }

  private var shape: String {
    switch self {
    case .stop: ##"<rect x="3.5" y="3.5" width="9" height="9" rx="2" fill="#000"/>"##
    case .start: ##"<path d="M5 3.6v8.8c0 .7.7 1.1 1.3.7l6.6-4.4c.5-.3.5-1 0-1.4L6.3 2.9C5.7 2.5 5 2.9 5 3.6z" fill="#000"/>"##
    case .link: ##"<path d="M6.6 9.4a3 3 0 0 0 4.3.1l2-2a3 3 0 0 0-4.3-4.3l-1 1M9.4 6.6a3 3 0 0 0-4.3-.1l-2 2a3 3 0 0 0 4.3 4.3l1-1" stroke="#000" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round"/>"##
    case .check: ##"<path d="M3.5 8.5l3 3 6-7" stroke="#000" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"/>"##
    }
  }

  private static var cache: [Glyph: NSImage] = [:]
}

/// A turning arc on a pale ring.
struct Spinner: View {
  @Environment(\.accessibilityReduceMotion) private var still

  var body: some View {
    TimelineView(.animation(minimumInterval: still ? 0.5 : 1.0 / 30)) { context in
      let turn = context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: still ? 4 : 0.8) / (still ? 4 : 0.8)
      ZStack {
        Circle().stroke(Palette.ring, lineWidth: 1.75)
        Circle().trim(from: 0, to: 0.25)
          .stroke(Palette.secondary, style: StrokeStyle(lineWidth: 1.75, lineCap: .round))
          .rotationEffect(.degrees(turn * 360))
      }
      .padding(1.75)
      .frame(width: 14, height: 14)
    }
    .accessibilityHidden(true)
  }
}
/// The transparent background: Liquid Glass on macOS 26, the menu's blur before it.
struct PanelMaterial: NSViewRepresentable {
  static var isGlass: Bool {
    if #available(macOS 26.0, *) { true } else { false }
  }

  func makeNSView(context: Context) -> NSView {
    if #available(macOS 26.0, *) {
      // Glass casts a faint shadow past its edges. Left in, it fills the window's corners and macOS gives the
      // window a square shadow and outline, so clip it to the panel's shape.
      let clip = NSView()
      clip.wantsLayer = true
      clip.layer?.cornerRadius = Metrics.radius
      clip.layer?.cornerCurve = .continuous
      clip.layer?.masksToBounds = true
      let glass = NSGlassEffectView(frame: clip.bounds)
      glass.cornerRadius = Metrics.radius
      glass.autoresizingMask = [.width, .height]
      clip.addSubview(glass)
      return clip
    }
    let blur = NSVisualEffectView()
    blur.material = .menu
    blur.blendingMode = .behindWindow
    blur.state = .active
    let r = Metrics.radius
    let mask = NSImage(size: NSSize(width: r * 2 + 1, height: r * 2 + 1), flipped: false) { rect in
      NSColor.black.setFill()
      NSBezierPath(roundedRect: rect, xRadius: r, yRadius: r).fill()
      return true
    }
    mask.capInsets = NSEdgeInsets(top: r, left: r, bottom: r, right: r)
    mask.resizingMode = .stretch
    blur.maskImage = mask
    return blur
  }

  func updateNSView(_ view: NSView, context: Context) {}
}
