import AppKit
import LocoCore

/// Page pictures, read from disk once per picture and let go when the panel closes.
@MainActor
enum SnapshotImages {
  private struct Loaded {
    let taken: Date?
    let image: NSImage?
    let blank: Bool
  }
  private static var cache: [UUID: Loaded] = [:]

  /// The first picture that shows something. `blank` says there was one, with nothing in it.
  static func first(of ref: PictureRef) -> (image: NSImage?, blank: Bool) {
    var blank = false
    for shot in ref.ids {
      let l = load(shot.id, taken: shot.taken)
      if l.blank { blank = true } else if let image = l.image { return (image, false) }
    }
    return (nil, blank)
  }

  static func forget() { cache = [:] }

  private static func load(_ id: UUID, taken: Date?) -> Loaded {
    if let hit = cache[id], hit.taken == taken { return hit }
    let image = NSImage(contentsOf: Snapshotter.file(for: id))
    let l = Loaded(taken: taken, image: image, blank: image.map(isBlank) ?? false)
    cache[id] = l
    return l
  }

  /// One flat colour all over: the page hadn't drawn anything yet.
  static func isBlank(_ image: NSImage) -> Bool {
    guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return true }
    let w = 64, h = 40
    var px = [UInt8](repeating: 0, count: w * h * 4)
    let drawn = px.withUnsafeMutableBytes { raw -> Bool in
      guard let c = CGContext(data: raw.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                              space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
      c.interpolationQuality = .medium
      c.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
      return true
    }
    guard drawn else { return false }
    for channel in 0..<3 {
      var low = UInt8.max, high = UInt8.min
      for i in stride(from: channel, to: px.count, by: 4) { low = min(low, px[i]); high = max(high, px[i]) }
      if high - low > 6 { return false }
    }
    return true
  }
}
