import CoreGraphics

/// Where a window that was moved by hand goes back to.
public enum WindowPlace {
  /// How much of the top bar has to stay on the screen, so the window can always be taken hold of again.
  static let grip = CGSize(width: 120, height: 40)

  /// The same place, moved only as far as it takes to keep the top bar in reach. Nil when no screen shows any of it,
  /// as when its display was unplugged.
  /// - Parameter screens: the usable part of each, with y going up.
  public static func fit(_ frame: CGRect, in screens: [CGRect]) -> CGRect? {
    func shown(_ s: CGRect) -> CGFloat {
      let i = s.intersection(frame)
      return i.isNull ? 0 : i.width * i.height
    }
    guard let screen = screens.max(by: { shown($0) < shown($1) }), shown(screen) > 0 else { return nil }
    var out = frame
    out.origin.x = min(max(frame.minX, screen.minX + grip.width - frame.width), screen.maxX - grip.width)
    let top = min(max(frame.maxY, screen.minY + grip.height), screen.maxY)
    out.origin.y = top - frame.height
    return out
  }
}
