import CoreGraphics
import Testing
@testable import LocoCore

@Suite struct WindowPlaceTests {
  let main = CGRect(x: 0, y: 0, width: 1512, height: 944), side = CGRect(x: 1512, y: 0, width: 1920, height: 1055)
  let size = CGSize(width: 752, height: 534)

  func at(_ x: CGFloat, _ y: CGFloat) -> CGRect { CGRect(origin: CGPoint(x: x, y: y), size: size) }

  @Test func staysWhereItWasPut() {
    #expect(WindowPlace.fit(at(200, 300), in: [main, side]) == at(200, 300))
    #expect(WindowPlace.fit(at(2000, 100), in: [main, side]) == at(2000, 100))
  }

  @Test func partlyOffTheSideOrBottomIsFine() {
    #expect(WindowPlace.fit(at(-300, 300), in: [main]) == at(-300, 300))
    #expect(WindowPlace.fit(at(300, -400), in: [main]) == at(300, -400))
  }

  @Test func theTopBarStaysInReach() {
    #expect(WindowPlace.fit(at(1500, 300), in: [main]) == at(1392, 300))
    #expect(WindowPlace.fit(at(-740, 300), in: [main]) == at(-632, 300))
    // Under the menu bar, and below the bottom.
    #expect(WindowPlace.fit(at(200, 600), in: [main]) == at(200, 410))
    #expect(WindowPlace.fit(at(200, -520), in: [main]) == at(200, -494))
  }

  @Test func aMissingScreenGivesNoPlace() {
    #expect(WindowPlace.fit(at(2000, 100), in: [main]) == nil)
    #expect(WindowPlace.fit(at(0, 0), in: []) == nil)
  }
}
