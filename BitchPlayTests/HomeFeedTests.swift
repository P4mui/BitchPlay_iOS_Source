import XCTest

@testable import BitchPlay

@MainActor
final class ExplorePageTests: XCTestCase {
  func testReturningToLoadedPageNeverRequestsOrClearsContent() async {
    let page = ExplorePage<String>()
    await page.load { ["Feel good", "Energize"] }
    for _ in 0..<10 {
      await page.load {
        XCTFail("Returning to the category should reuse the loaded page")
        return []
      }
    }
    guard case .value(let items) = page.state else { return XCTFail("Lost categories") }
    XCTAssertEqual(items, ["Feel good", "Energize"])
  }

  func testRefreshKeepsVisibleCategoriesUntilReplacementIsReady() async {
    let page = ExplorePage<String>()
    await page.load { ["original"] }
    await page.load(refresh: true) { throw URLError(.notConnectedToInternet) }
    await page.load(refresh: true) { [] }
    await page.load(refresh: true) {
      guard case .value(let visible) = page.state else {
        XCTFail("Refresh removed the grid")
        return []
      }
      XCTAssertEqual(visible, ["original"])
      return ["updated"]
    }
    guard case .value(let items) = page.state else { return XCTFail("Missing refresh") }
    XCTAssertEqual(items, ["updated"])
  }

  func testDelayedResponseCannotOverwriteANewerPage() async {
    let page = ExplorePage<String>()
    await page.load {
      await page.load(refresh: true) { ["latest"] }
      return ["late"]
    }
    guard case .value(let items) = page.state else { return XCTFail("Missing page") }
    XCTAssertEqual(items, ["latest"])
  }

  func testCancelledFirstAppearanceCanRetry() async {
    let page = ExplorePage<String>()
    let task = Task {
      await page.load {
        withUnsafeCurrentTask { $0?.cancel() }
        return ["cancelled"]
      }
    }
    await task.value
    guard case .idle = page.state else { return XCTFail("Cancelled result was published") }
    await page.load { ["retried"] }
    guard case .value(let items) = page.state else { return XCTFail("Retry failed") }
    XCTAssertEqual(items, ["retried"])
  }
}

@MainActor
final class HomeFeedTests: XCTestCase {
  private func shelves(_ app: AppModel) -> [String] {
    if case .value(let rows) = app.home { return rows.map(\.title) }
    return []
  }
  private func shelf(_ title: String) -> HomeShelf { .init(title: title, items: []) }
  func testFailedRefreshKeepsVisibleShelvesAndPagination() async {
    let calls = HomeCallCounter()
    let first = shelf("first")
    let next = shelf("next")
    let refreshed = shelf("refreshed")
    let app = AppModel(
      stateURL: URL(fileURLWithPath: "/tmp/bp-home-test-" + UUID().uuidString),
      homeRequest: {
        switch await calls.increment() {
        case 1: return .init(shelves: [first], continuation: "cursor")
        case 2: throw URLError(.notConnectedToInternet)
        default: return .init(shelves: [refreshed], continuation: nil)
        }
      }, homeSupplementRequest: { _ in [] },
      homeContinuationRequest: { _ in .init(shelves: [next], continuation: nil) })
    await app.loadHome()
    await app.loadHome(force: true)
    XCTAssertEqual(shelves(app), ["first"])
    await app.loadMoreHome()
    XCTAssertEqual(shelves(app), ["first", "next"])
    await app.loadHome(force: true)
    XCTAssertEqual(shelves(app), ["refreshed"])
  }
  func testEmptyRefreshKeepsVisibleHomeAndExploreAndHomePagination() async {
    let homeCalls = HomeCallCounter(), exploreCalls = HomeCallCounter()
    let home = shelf("home"), explore = shelf("explore"), next = shelf("next")
    let fresh = shelf("fresh")
    let app = AppModel(
      stateURL: URL(fileURLWithPath: "/tmp/bp-home-test-" + UUID().uuidString),
      homeRequest: {
        switch await homeCalls.increment() {
        case 1: return .init(shelves: [home], continuation: "cursor")
        case 2: return .init(shelves: [], continuation: nil)
        default: return .init(shelves: [fresh], continuation: nil)
        }
      }, homeSupplementRequest: { _ in [] },
      homeContinuationRequest: { _ in .init(shelves: [next], continuation: nil) },
      exploreRequest: {
        switch await exploreCalls.increment() {
        case 1: return [explore]
        case 2: return []
        default: return [fresh]
        }
      })
    await app.loadHome()
    await app.loadExplore()
    await app.loadHome(force: true)
    await app.loadExplore(force: true)
    XCTAssertEqual(shelves(app), ["home"])
    if case .value(let rows) = app.explore { XCTAssertEqual(rows.map(\.title), ["explore"]) }
    else { XCTFail("The visible Explore feed should survive an empty refresh") }
    await app.loadMoreHome()
    XCTAssertEqual(shelves(app), ["home", "next"])
    await app.loadHome(force: true)
    await app.loadExplore(force: true)
    XCTAssertEqual(shelves(app), ["fresh"])
    if case .value(let rows) = app.explore { XCTAssertEqual(rows.map(\.title), ["fresh"]) }
    else { XCTFail("The next nonempty response should replace the visible Explore feed") }
  }

  func testExploreRefreshKeepsContentAndIgnoresSupersededResponses() async throws {
    let calls = HomeCallCounter()
    let old = shelf("old")
    let fresh = shelf("fresh")
    let app = AppModel(
      stateURL: URL(fileURLWithPath: "/tmp/bp-home-test-" + UUID().uuidString),
      exploreRequest: {
        switch await calls.increment() {
        case 1: return [old]
        case 2: throw URLError(.notConnectedToInternet)
        case 3:
          try await Task.sleep(for: .milliseconds(200))
          return [old]
        default: return [fresh]
        }
      })
    await app.loadExplore()
    await app.loadExplore(force: true)
    if case .value(let rows) = app.explore { XCTAssertEqual(rows.map(\.title), ["old"]) }
    else { XCTFail("Refresh discarded the visible feed") }
    let slow = Task { await app.loadExplore(force: true) }
    while await calls.value < 3 { await Task.yield() }
    await app.loadExplore(force: true)
    await slow.value
    if case .value(let rows) = app.explore { XCTAssertEqual(rows.map(\.title), ["fresh"]) }
    else { XCTFail("Latest feed was not published") }
  }
  func testCoreIsVisibleWhileSupplementIsPendingAndOptionalFailureKeepsIt() async throws {
    let core = shelf("core")
    let extra = shelf("extra")
    let app = AppModel(
      stateURL: URL(fileURLWithPath: "/tmp/bp-home-test-" + UUID().uuidString),
      homeRequest: { .init(shelves: [core], continuation: nil) },
      homeSupplementRequest: { id in
        try await Task.sleep(for: .milliseconds(200))
        if id == "FEmusic_new_releases" { throw URLError(.notConnectedToInternet) }
        return [extra]
      })
    let task = Task { await app.loadHome() }
    try await Task.sleep(for: .milliseconds(50))
    XCTAssertEqual(shelves(app), ["core"])
    await task.value
    XCTAssertEqual(shelves(app), ["core", "extra"])
  }
  func testContinuationPreservesOrderDeduplicatesAndStopsRepeatedToken() async {
    let first = shelf("first")
    let second = shelf("second")
    let extra = shelf("extra")
    let calls = HomeCallCounter()
    let app = AppModel(
      stateURL: URL(fileURLWithPath: "/tmp/bp-home-test-" + UUID().uuidString),
      homeRequest: { .init(shelves: [first], continuation: "next") },
      homeSupplementRequest: {
        try await Task.sleep(for: .milliseconds(30))
        return $0 == "FEmusic_new_releases" ? [extra] : []
      },
      homeContinuationRequest: { _ in
        await calls.increment()
        return .init(shelves: [first, second], continuation: "next")
      })
    await app.loadHome()
    await app.loadMoreHome()
    await app.loadMoreHome()
    XCTAssertEqual(shelves(app), ["first", "extra", "second"])
    let count = await calls.value
    XCTAssertEqual(count, 1)
    XCTAssertFalse(app.homeLoadingMore)
  }
  func testLateOldHomeCannotOverwriteRefreshedFeed() async throws {
    let calls = HomeCallCounter()
    let old = shelf("old")
    let fresh = shelf("fresh")
    let app = AppModel(
      stateURL: URL(fileURLWithPath: "/tmp/bp-home-test-" + UUID().uuidString),
      homeRequest: {
        let count = await calls.increment()
        if count == 1 { try await Task.sleep(for: .milliseconds(200)) }
        return .init(shelves: [count == 1 ? old : fresh], continuation: nil)
      }, homeSupplementRequest: { _ in [] })
    let oldTask = Task { await app.loadHome() }
    try await Task.sleep(for: .milliseconds(40))
    await app.loadHome(force: true)
    await oldTask.value
    XCTAssertEqual(shelves(app), ["fresh"])
  }
}
private actor HomeCallCounter {
  var value = 0
  @discardableResult func increment() -> Int {
    value += 1
    return value
  }
}
