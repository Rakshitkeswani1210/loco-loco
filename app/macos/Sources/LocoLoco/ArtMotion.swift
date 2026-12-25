import AppKit
import SwiftUI

/// The small loops the octopus plays on an empty screen, from the approved board (clover/octopus-animations: 2, 11, 16
/// and 19). They move parts of the same drawing `Art` shows, so with Reduce Motion the still picture is that drawing.
/// Core Animation plays them, so Loco Loco itself does no work while they run.
struct ArtMotion {
  /// Which way a part moves. Points are in the drawing's own 512-wide space.
  enum Kind {
    case shift([CGPoint])
    case turn([CGFloat], at: CGPoint)
    case tall([CGFloat], at: CGPoint)
    case wide([CGFloat], at: CGPoint)
    case fade([CGFloat])
  }

  struct Move {
    /// Positions in the drawing, in the order its SVG draws them.
    let parts: ClosedRange<Int>
    /// 0 to 1, one for each value.
    let times: [Double]
    let kind: Kind
  }

  let seconds: Double
  /// For a part with two moves, the first carries the second.
  let moves: [Move]

  private static func blink(_ parts: ClosedRange<Int>, at time: Double, y: CGFloat, shut: CGFloat) -> Move {
    Move(parts: parts, times: [0, time, time + 0.03, time + 0.06, 1], kind: .tall([1, 1, shut, 1, 1], at: CGPoint(x: 256, y: y)))
  }

  private static func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }

  static let all: [Art: ArtMotion] = [
    // Its eyes follow three lines, then blink on the way back to the first.
    .looking: ArtMotion(seconds: 4.8, moves: [
      Move(parts: 10...13, times: [0, 0.22, 0.28, 0.5, 0.56, 0.78, 0.86, 1],
           kind: .shift([p(-13, -9), p(13, -9), p(-13, 1), p(13, 1), p(-13, 10), p(13, 10), p(13, 10), p(-13, -9)])),
      blink(10...13, at: 0.86, y: 222, shut: 0.08),
    ]),
    // A slow breath. The body rises, and the legs and arms stretch by as much, so they stay joined.
    .nothingOpen: ArtMotion(seconds: 4.4, moves: [
      Move(parts: 0...0, times: [0, 0.5, 1], kind: .wide([1, 1 - 6 / 90, 1], at: p(256, 456))),
      Move(parts: 1...1, times: [0, 0.5, 1], kind: .shift([p(0, 0), p(0, -6), p(0, 0)])),
      Move(parts: 2...3, times: [0, 0.5, 1], kind: .tall([1, 1 + 6 / 136, 1], at: p(256, 438))),
      Move(parts: 4...5, times: [0, 0.5, 1], kind: .tall([1, 1 + 6 / 108, 1], at: p(256, 398))),
      Move(parts: 6...10, times: [0, 0.5, 1], kind: .shift([p(0, 0), p(0, -6), p(0, 0)])),
      Move(parts: 11...11, times: [0, 0.04, 0.24, 0.62, 0.8, 1], kind: .shift([p(-8, 14), p(-8, 14), p(0, 0), p(0, 0), p(6, -12), p(6, -12)])),
      Move(parts: 11...11, times: [0, 0.04, 0.24, 0.62, 0.8, 1], kind: .fade([0, 0, 1, 1, 0, 0])),
      Move(parts: 12...12, times: [0, 0.24, 0.44, 0.74, 0.94, 1], kind: .shift([p(-8, 14), p(-8, 14), p(0, 0), p(0, 0), p(6, -12), p(6, -12)])),
      Move(parts: 12...12, times: [0, 0.24, 0.44, 0.74, 0.94, 1], kind: .fade([0, 0, 1, 1, 0, 0])),
    ]),
    // Two small waves of the letter, then a rest and a blink.
    .ask: ArtMotion(seconds: 3.6, moves: [
      Move(parts: 11...12, times: [0, 0.1, 0.21, 0.32, 0.44, 1], kind: .turn([0, 5, -9, 3, 0, 0], at: p(430, 172))),
      blink(9...10, at: 0.66, y: 218, shut: 0.22),
    ]),
    // The plug almost reaches the socket, twice. The arm stretches with it, and the eyes watch.
    .noCopilot: ArtMotion(seconds: 4, moves: [
      Move(parts: 11...12, times: [0, 0.2, 0.3, 0.39, 0.48, 0.64, 1],
           kind: .shift([p(0, 0), p(0, 0), p(0, -11), p(0, -4), p(0, -11), p(0, 0), p(0, 0)])),
      Move(parts: 5...5, times: [0, 0.2, 0.3, 0.39, 0.48, 0.64, 1],
           kind: .tall([1, 1, 1 + 11 / 52, 1 + 4 / 52, 1 + 11 / 52, 1, 1], at: p(370, 290))),
      Move(parts: 13...13, times: [0, 0.2, 0.3, 0.39, 0.48, 0.64, 1],
           kind: .shift([p(0, 0), p(0, 0), p(0, 5), p(0, 1), p(0, 5), p(0, 0), p(0, 0)])),
      Move(parts: 9...10, times: [0, 0.14, 0.26, 0.58, 0.72, 1], kind: .shift([p(0, 0), p(0, 0), p(14, -7), p(14, -7), p(0, 0), p(0, 0)])),
      blink(9...10, at: 0.8, y: 218, shut: 0.22),
    ]),
  ]
}

/// An empty screen's drawing: moving when it has a loop, still otherwise.
struct OctopusArt: View {
  let art: Art
  @Environment(\.colorScheme) private var scheme
  @Environment(\.accessibilityReduceMotion) private var still

  var body: some View {
    if !still, let motion = ArtMotion.all[art] {
      MovingArt(art: art, motion: motion, dark: scheme == .dark).frame(width: 160, height: 140).id("\(art) \(scheme)")
    } else {
      Image(nsImage: art.image(dark: scheme == .dark))
    }
  }
}

private struct MovingArt: NSViewRepresentable {
  let art: Art
  let motion: ArtMotion
  let dark: Bool

  func makeNSView(context: Context) -> NSView { ArtLayers(svg: art.svg(dark: dark), motion: motion) }
  func updateNSView(_ view: NSView, context: Context) {}
}

/// The drawing as one layer per shape, so each can move and stays sharp at any scale.
private final class ArtLayers: NSView {
  private static let size = CGSize(width: 160, height: 140)
  /// From the SVG's viewBox, "0 20 512 448", to 160 × 140.
  private static let scale: CGFloat = 160 / 512
  private static let fit = CGAffineTransform(scaleX: scale, y: scale).translatedBy(x: 0, y: -20)

  init(svg: String, motion: ArtMotion) {
    super.init(frame: CGRect(origin: .zero, size: Self.size))
    let root = CALayer()
    layer = root
    wantsLayer = true
    for (i, shape) in Self.shapes(svg).enumerated() {
      var top: CALayer = shape
      for move in motion.moves.reversed() where move.parts.contains(i) { top = Self.carry(top, move, seconds: motion.seconds) }
      root.addSublayer(top)
    }
  }

  @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

  // Down is down, as in the SVG. AppKit flips the layer to match; flipping it here too stands the octopus on its head.
  override var isFlipped: Bool { true }

  // The panel handles its own clicks.
  override func hitTest(_ point: NSPoint) -> NSView? { nil }

  override func viewDidChangeBackingProperties() {
    super.viewDidChangeBackingProperties()
    let scale = window?.backingScaleFactor ?? 2
    func sharpen(_ l: CALayer) { l.contentsScale = scale; l.sublayers?.forEach(sharpen) }
    layer.map(sharpen)
  }

  /// A layer around `inner` that makes the move, over and over.
  private static func carry(_ inner: CALayer, _ move: ArtMotion.Move, seconds: Double) -> CALayer {
    let layer = CALayer()
    var pivot = CGPoint(x: size.width / 2, y: size.height / 2)
    let animation = CAKeyframeAnimation()
    switch move.kind {
    case .shift(let to):
      animation.keyPath = "transform.translation"
      animation.values = to.map { NSValue(size: NSSize(width: $0.x * scale, height: $0.y * scale)) }
    case .turn(let degrees, let at):
      animation.keyPath = "transform.rotation.z"
      animation.values = degrees.map { $0 * .pi / 180 }
      pivot = at.applying(fit)
    case .tall(let by, let at):
      animation.keyPath = "transform.scale.y"
      animation.values = by
      pivot = at.applying(fit)
    case .wide(let by, let at):
      animation.keyPath = "transform.scale.x"
      animation.values = by
      pivot = at.applying(fit)
    case .fade(let to):
      animation.keyPath = "opacity"
      animation.values = to
    }
    layer.bounds = CGRect(origin: .zero, size: size)
    layer.anchorPoint = CGPoint(x: pivot.x / size.width, y: pivot.y / size.height)
    layer.position = pivot
    animation.keyTimes = move.times.map { NSNumber(value: $0) }
    animation.timingFunctions = Array(repeating: CAMediaTimingFunction(controlPoints: 0.45, 0, 0.55, 1), count: move.times.count - 1)
    animation.duration = seconds
    animation.repeatCount = .infinity
    animation.isRemovedOnCompletion = false
    animation.preferredFrameRateRange = CAFrameRateRange(minimum: 24, maximum: 60, preferred: 30)
    layer.add(animation, forKey: "move")
    layer.addSublayer(inner)
    return layer
  }

  // MARK: Reading the drawing

  private static func shapes(_ svg: String) -> [CAShapeLayer] {
    guard let root = try? XMLDocument(xmlString: svg).rootElement() else { return [] }
    return shapes(in: root, fit)
  }

  private static func shapes(in parent: XMLElement, _ place: CGAffineTransform) -> [CAShapeLayer] {
    (parent.children ?? []).compactMap { $0 as? XMLElement }.flatMap { e -> [CAShapeLayer] in
      func text(_ name: String) -> String? { e.attribute(forName: name)?.stringValue }
      func n(_ name: String) -> CGFloat { CGFloat(Double(text(name) ?? "") ?? 0) }
      let path: CGPath
      switch e.name {
      case "g":
        // The only one is the letter's tilt: rotate(degrees x y).
        let r = numbers(text("transform") ?? "")
        guard r.count == 3 else { return shapes(in: e, place) }
        return shapes(in: e, place.translatedBy(x: r[1], y: r[2]).rotated(by: r[0] * .pi / 180).translatedBy(x: -r[1], y: -r[2]))
      case "circle": path = CGPath(ellipseIn: CGRect(x: n("cx") - n("r"), y: n("cy") - n("r"), width: n("r") * 2, height: n("r") * 2), transform: nil)
      case "ellipse": path = CGPath(ellipseIn: CGRect(x: n("cx") - n("rx"), y: n("cy") - n("ry"), width: n("rx") * 2, height: n("ry") * 2), transform: nil)
      case "rect": path = CGPath(roundedRect: CGRect(x: n("x"), y: n("y"), width: n("width"), height: n("height")), cornerWidth: n("rx"), cornerHeight: n("rx"), transform: nil)
      case "path": path = curve(text("d") ?? "")
      default: return []
      }
      let layer = CAShapeLayer()
      layer.frame = CGRect(origin: .zero, size: size)
      layer.path = path.transformed(by: place)
      layer.fillColor = color(text("fill"))
      layer.strokeColor = color(text("stroke"))
      layer.lineWidth = n("stroke-width") * scale
      layer.lineCap = .round
      layer.lineJoin = .round
      return [layer]
    }
  }

  private static func numbers(_ s: String) -> [CGFloat] {
    s.matches(of: /-?[0-9]+(?:\.[0-9]+)?/).compactMap { Double($0.output).map { CGFloat($0) } }
  }

  /// The path commands the drawings use, all of them absolute: M L H V C Q Z.
  private static func curve(_ d: String) -> CGPath {
    let path = CGMutablePath()
    for part in d.matches(of: /([MLHVCQZ])([^MLHVCQZ]*)/) {
      let v = numbers(String(part.output.2))
      func p(_ i: Int) -> CGPoint { CGPoint(x: v[i], y: v[i + 1]) }
      switch part.output.1 {
      case "M": path.move(to: p(0))
      case "L": for i in stride(from: 0, to: v.count - 1, by: 2) { path.addLine(to: p(i)) }
      case "H": path.addLine(to: CGPoint(x: v[0], y: path.currentPoint.y))
      case "V": path.addLine(to: CGPoint(x: path.currentPoint.x, y: v[0]))
      case "C": for i in stride(from: 0, to: v.count - 5, by: 6) { path.addCurve(to: p(i + 4), control1: p(i), control2: p(i + 2)) }
      case "Q": for i in stride(from: 0, to: v.count - 3, by: 4) { path.addQuadCurve(to: p(i + 2), control: p(i)) }
      default: path.closeSubpath()
      }
    }
    return path
  }

  private static func color(_ hex: String?) -> CGColor? {
    guard let hex, hex.hasPrefix("#"), let v = Int(hex.dropFirst(), radix: 16) else { return nil }
    return CGColor(srgbRed: CGFloat(v >> 16 & 255) / 255, green: CGFloat(v >> 8 & 255) / 255, blue: CGFloat(v & 255) / 255, alpha: 1)
  }
}

private extension CGPath {
  func transformed(by t: CGAffineTransform) -> CGPath {
    var t = t
    return copy(using: &t) ?? self
  }
}
