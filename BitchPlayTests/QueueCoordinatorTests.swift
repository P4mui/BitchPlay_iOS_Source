import XCTest

@testable import BitchPlay

final class QueueCoordinatorTests: XCTestCase {
  func testConsumedManualEntriesArePrunedOnlyAfterReturningToContext() {
    let queue = [
      song("history"), song("m1", .user), song("m2", .user), song("context"),
      song("auto", .autoplay),
    ]
    XCTAssertEqual(QueueCoordinator.consumedManualIndices(in: queue, index: 2), [])
    XCTAssertEqual(QueueCoordinator.consumedManualIndices(in: queue, index: 3), [1, 2])
    XCTAssertEqual(QueueCoordinator.consumedManualIndices(in: queue, index: 4), [])
    XCTAssertEqual(QueueCoordinator.consumedManualIndices(in: queue, index: -1), [])
  }
  private func song(_ id: String, _ tier: QueueTier = .context) -> Song {
    QueueCoordinator.entry(Song(videoId: id, title: id, artist: "Reference"), tier: tier)
  }
  func testContextSwitchPreservesManualQueueAfterTheSelectedTrack() {
    let manual = song("manual", .user)
    let result = QueueCoordinator.context(
      [song("a"), song("b"), song("c")], selected: 1,
      current: [song("old"), manual, song("old-context")], index: 0)
    XCTAssertEqual(result.map(\.id), ["a", "b", "manual", "c"])
    XCTAssertEqual(result[2].queueEntryID, manual.queueEntryID)
  }
  func testManualInsertionStaysAheadOfContextAndAutoplay() {
    let queue = [
      song("current"), song("m1", .user), song("m2", .user), song("context"),
      song("auto", .autoplay),
    ]
    XCTAssertEqual(QueueCoordinator.manualInsertion(in: queue, index: 0, playNext: true), 1)
    XCTAssertEqual(QueueCoordinator.manualInsertion(in: queue, index: 0, playNext: false), 3)
    let reordered = QueueCoordinator.sections(
      Array(queue.dropFirst()), shuffled: true, avoidIdentity: true)
    XCTAssertEqual(Array(reordered.prefix(2)).map(\.id), ["m1", "m2"])
    XCTAssertEqual(reordered.last?.id, "auto")
  }
  func testContextJumpKeepsManualQueueAndFollowingRecommendations() throws {
    let queue = [
      song("current"), song("manual", .user), song("skipped"), song("target"), song("after"),
      song("auto", .autoplay),
    ]
    let result = try XCTUnwrap(QueueCoordinator.jump(in: queue, index: 0, target: 3))
    XCTAssertEqual(result.queue.map(\.id), ["current", "target", "manual", "after", "auto"])
    XCTAssertEqual(result.index, 1)
  }
  func testManualAndAutoplayJumpsRespectTheirAndroidRules() throws {
    let queue = [
      song("current"), song("m1", .user), song("m2", .user), song("context"),
      song("auto1", .autoplay), song("auto2", .autoplay),
    ]
    let manual = try XCTUnwrap(QueueCoordinator.jump(in: queue, index: 0, target: 2))
    XCTAssertEqual(manual.queue.map(\.id), ["current", "m2", "context", "auto1", "auto2"])
    let autoplay = try XCTUnwrap(QueueCoordinator.jump(in: queue, index: 0, target: 4))
    XCTAssertEqual(autoplay.queue.map(\.id), ["current", "auto1", "m1", "m2", "auto2"])
    XCTAssertEqual(autoplay.queue[1].queueTier, .context)
    XCTAssertEqual(autoplay.queue[1].queueEntryID, queue[4].queueEntryID)
  }
}
