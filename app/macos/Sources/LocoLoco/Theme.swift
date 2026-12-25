import AppKit
import SwiftUI

/// Sizes from the approved screens (clover/loco-loco-ui, "Final flow"). The panel is one size in every state.
enum Metrics {
  static let width: CGFloat = 752
  static let height: CGFloat = 534
  static let radius: CGFloat = 12
  static let rowRadius: CGFloat = 6
  /// Transparent room around the panel for its outer hairline.
  static let margin: CGFloat = 1
  static let gapBelowMenuBar: CGFloat = 5
  static let screenInset: CGFloat = 6
  /// Under the header, down to the panel's inset.
  static let contentY: CGFloat = 40
  static let contentHeight: CGFloat = 486
  /// Projects.
  static let sideX: CGFloat = 8
  static let sideWidth: CGFloat = 168
  static let sideRow: CGFloat = 30
  /// Pages: three across, each picture with 8pt around it that lights up under the pointer.
  static let gridWidth: CGFloat = 560
  static let cellWidth: CGFloat = 184
  static let picture = CGSize(width: 168, height: 108)
  static let footerY: CGFloat = 490
  /// The place's name, and the pages under it. Each has 8pt above its picture.
  static let headingY: CGFloat = 49
  static let headedY: CGFloat = 85
  /// The question under the buttons beside the heading.
  static let question = CGSize(width: 240, height: 104)
  static let questionAt = CGPoint(x: 500, y: 79)
  /// How far down the top bar goes. Its empty part moves the window.
  static let barHeight: CGFloat = 40
}

extension Color {
  init(hex v: Int) { self.init(.sRGB, red: Double(v >> 16 & 0xff) / 255, green: Double(v >> 8 & 0xff) / 255, blue: Double(v & 0xff) / 255) }
}

/// AppKit text colours on a solid surface. Secondary is nudged to pass 4.5:1 on white.
enum Palette {
  private static func make(_ light: NSColor, _ dark: NSColor, contrast: (NSColor, NSColor)? = nil) -> Color {
    Color(nsColor: NSColor(name: nil) { appearance in
      switch appearance.bestMatch(from: [.aqua, .darkAqua, .accessibilityHighContrastAqua, .accessibilityHighContrastDarkAqua]) {
      case .darkAqua?: dark
      case .accessibilityHighContrastDarkAqua?: contrast?.1 ?? dark
      case .accessibilityHighContrastAqua?: contrast?.0 ?? light
      default: light
      }
    })
  }
  private static func black(_ a: CGFloat) -> NSColor { NSColor(srgbRed: 0, green: 0, blue: 0, alpha: a) }
  private static func white(_ a: CGFloat) -> NSColor { NSColor(srgbRed: 1, green: 1, blue: 1, alpha: a) }
  private static func hex(_ v: UInt32) -> NSColor {
    NSColor(srgbRed: CGFloat(v >> 16 & 0xff) / 255, green: CGFloat(v >> 8 & 0xff) / 255, blue: CGFloat(v & 0xff) / 255, alpha: 1)
  }

  static let label = make(black(0.85), white(0.88), contrast: (black(1), white(1)))
  static let secondary = make(black(0.56), white(0.55), contrast: (black(0.72), white(0.72)))
  /// A page's project or date, under its name. Quiet on purpose: the name does the work.
  static let quiet = make(hex(0xd5d5d5), hex(0x5c5c60), contrast: (black(0.72), white(0.72)))
  static let surface = make(hex(0xffffff), hex(0x252527))
  static let hover = make(black(0.05), white(0.07), contrast: (black(0.1), white(0.14)))
  static let press = make(black(0.07), white(0.10), contrast: (black(0.14), white(0.2)))
  static let red = make(hex(0xd70015), hex(0xff453a))
  static let outerRing = make(black(0.14), black(0.7), contrast: (black(0.5), black(1)))
  static let innerRing = make(black(0), white(0.1), contrast: (black(0), white(0.4)))
  /// The projects' side.
  static let side = make(black(0.016), white(0.025), contrast: (black(0.04), white(0.06)))
  /// A page with no picture, and the edge of every picture.
  static let tile = make(hex(0xf6f6f6), hex(0x2f2f32))
  static let tileEdge = make(hex(0xefefef), white(0.08), contrast: (black(0.5), white(0.4)))
  static let line = make(hex(0xebebeb), white(0.09), contrast: (black(0.4), white(0.4)))
  static let pillEdge = make(hex(0xcfcfcf), white(0.22), contrast: (black(0.5), white(0.5)))
  /// What floats over the pages: the button on a picture, a hint, a question.
  static let raised = make(hex(0xffffff), hex(0x353538))
  static let raisedEdge = make(hex(0xdedede), white(0.16), contrast: (black(0.5), white(0.5)))
  /// A white button under the pointer.
  static let wash = make(hex(0xf2f2f2), hex(0x47474b))
  /// The button that says yes in a question.
  static let action = make(hex(0x1a1a1a), hex(0xf2f2f2))
  static let onAction = make(hex(0xffffff), hex(0x1a1a1a))
  /// A page waiting for its turn to start.
  static let waiting = make(hex(0x8a8a8a), hex(0x8a8a8e), contrast: (black(0.72), white(0.72)))
  static let ring = make(hex(0xe0e0e0), white(0.15))
  /// Something in the project is open.
  static let green = make(hex(0x28a745), hex(0x32c157))
  /// The window's own buttons, in macOS's colors.
  static let close = make(hex(0xff5f57), hex(0xff5f57))
  static let minimize = make(hex(0xfebc2e), hex(0xfebc2e))
  static let windowOff = make(hex(0xdadada), hex(0x4a4a4c), contrast: (hex(0xa8a8a8), hex(0x7c7c80)))
  /// The octopus's navy, around a button the arrow keys are on.
  static let focus = make(hex(0x16465a), hex(0xa9cbd6))
}

enum TimeText {
  /// "Today", "Nov 27" this year, "Nov 27, 2025" before.
  static func day(_ date: Date) -> String {
    Calendar.current.isDateInToday(date) ? "Today" : short(date)
  }

  /// "10:37 AM" today, "Oct 7" this year, "Oct 7, 2025" before.
  static func short(_ date: Date, now: Date = Date()) -> String {
    let cal = Calendar.current
    if cal.isDate(date, inSameDayAs: now) {
      // The formatter puts a narrow space before AM and PM; the design uses a full one.
      return date.formatted(date: .omitted, time: .shortened).replacingOccurrences(of: "\u{202F}", with: " ")
    }
    if cal.isDate(date, equalTo: now, toGranularity: .year) { return date.formatted(.dateTime.month(.abbreviated).day()) }
    return date.formatted(.dateTime.month(.abbreviated).day().year())
  }
}
