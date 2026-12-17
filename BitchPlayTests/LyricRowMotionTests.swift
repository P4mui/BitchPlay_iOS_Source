import XCTest

@testable import BitchPlay

final class LyricRowMotionTests: XCTestCase {
  func testTabletPlayerLayoutForFullScreenAndResizedWindows() {
    for size in [CGSize(width: 1180, height: 820), CGSize(width: 1366, height: 1024),
      CGSize(width: 1133, height: 744)] {
      XCTAssertTrue(MusicDisplayLayout.tabletPlayerUsesColumns(size: size), "\(size)")
    }
    for size in [CGSize(width: 820, height: 1180), CGSize(width: 1024, height: 1366),
      CGSize(width: 900, height: 800), CGSize(width: 1000, height: 600),
      CGSize(width: 852, height: 600), .zero] {
      XCTAssertFalse(MusicDisplayLayout.tabletPlayerUsesColumns(size: size), "\(size)")
    }
  }

  func testWordCurveFollowsSevenNativeAdeleRises() {
    let observations: [(Double, Double)] = [
      (0.05, 0.1227), (0.10, 0.3706), (0.15, 0.5971), (0.20, 0.7644),
      (0.25, 0.8742), (0.30, 0.9365), (0.35, 0.9697), (0.40, 0.9868),
    ]
    let curve = LyricRowMotion.curve(wordTimed: true)
    for (elapsed, travel) in observations {
      XCTAssertEqual(curve.value(at: elapsed / 0.43), travel, accuracy: 0.075)
    }
    for steps in 0...3 {
      XCTAssertEqual(
        LyricRowMotion.offset(delta: 190, progress: 1, steps: steps, wordTimed: true),
        0, accuracy: 0.0001)
    }
  }

  func testRowsMeetTheirFinalPositionAndOnlyFollowingRowsLag() {
    for steps in 0...5 {
      XCTAssertEqual(
        LyricRowMotion.offset(delta: 150, progress: 0, steps: steps), 0, accuracy: 0.0001)
      XCTAssertEqual(
        LyricRowMotion.offset(delta: 150, progress: 1, steps: steps), 0, accuracy: 0.0001)
    }
    XCTAssertEqual(LyricRowMotion.offset(delta: 150, progress: 0.25, steps: 0), 0)
    let first = LyricRowMotion.offset(delta: 150, progress: 0.25, steps: 1)
    let third = LyricRowMotion.offset(delta: 150, progress: 0.25, steps: 3)
    XCTAssertGreaterThan(first, 0)
    XCTAssertGreaterThan(third, first)
    XCTAssertEqual(LyricRowMotion.offset(delta: -150, progress: 0.25, steps: 3), -third)
    XCTAssertEqual(LyricRowMotion.offset(delta: 150, progress: 0.25, steps: 20), third)
  }
}
