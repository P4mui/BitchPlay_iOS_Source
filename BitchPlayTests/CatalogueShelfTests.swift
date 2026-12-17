import XCTest
@testable import BitchPlay

final class CatalogueShelfTests: XCTestCase {
  private func card(_ id: String, title: String = "Release") -> [String: Any] {
    ["musicTwoRowItemRenderer": [
      "title": ["runs": [["text": title]]], "subtitle": ["runs": [["text": "Single • 2026"]]],
      "navigationEndpoint": ["browseEndpoint": ["browseId": id]]]]
  }

  func testShelfUsesTheHeaderLinkInsteadOfAChildReleaseOrItsPlayButton() throws {
    var release = card("MPRE-child")
    var renderer = release["musicTwoRowItemRenderer"] as! [String: Any]
    renderer["overlay"] = ["watchEndpoint": ["videoId": "play-overlay"]]
    release["musicTwoRowItemRenderer"] = renderer
    let title: [String: Any] = ["runs": [["text": "Singles & EPs",
      "navigationEndpoint": ["browseEndpoint": ["browseId": "MPAD-artist", "params": "exact%3D"]]]]]
    let root = JSON(["musicCarouselShelfRenderer": [
      "header": ["musicCarouselShelfBasicHeaderRenderer": ["title": title]],
      "contents": [release]]])
    let shelf = try XCTUnwrap(InnertubeParser.home(root).first)
    XCTAssertEqual(shelf.moreEndpoint, BrowseEndpoint(id: "MPAD-artist", params: "exact%3D"))
    XCTAssertEqual(shelf.items.first?.browseId, "MPRE-child")
    XCTAssertNil(shelf.items.first?.videoId)
    let old = Data(#"{"title":"Saved shelf","subtitle":"","items":[]}"#.utf8)
    XCTAssertNil(try JSONDecoder().decode(HomeShelf.self, from: old).moreEndpoint)
  }

  func testFullGridAndContinuationPreserveOrderExcludeOtherBranchesAndDeduplicate() {
    let initial = JSON(["gridRenderer": ["items": [card("one"), card("two"), card("one")],
      "continuations": [["nextContinuationData": ["continuation": "next"]]]]])
    let first = InnertubeParser.catalogueShelf(initial)
    XCTAssertEqual(first.items.map(\.id), ["one", "two"])
    XCTAssertEqual(first.continuation, "next")
    let next = JSON(["continuationContents": [
      "gridContinuation": ["items": [card("three"), card("four")]],
      "musicShelfContinuation": ["contents": [card("not-part-of-grid")]]]])
    XCTAssertEqual(InnertubeParser.catalogueShelf(next).items.map(\.id), ["three", "four"])
    let modern = JSON(["onResponseReceivedActions": [["appendContinuationItemsAction": [
      "continuationItems": [card("actual"), ["continuationItemRenderer": [
        "continuationEndpoint": ["continuationCommand": ["token": "modern-next"]]]]]]]]])
    XCTAssertEqual(InnertubeParser.catalogueShelf(modern).items.map(\.id), ["actual"])
    XCTAssertEqual(InnertubeParser.catalogueShelf(modern).continuation, "modern-next")
  }

  @MainActor
  func testFullShelfRetriesWithoutDroppingTheLoadedGridOrRepeatingItsToken() async {
    let initial = ShelfItem(id: "one", title: "One", subtitle: "", browseId: "MPRE-one")
    let next = ShelfItem(id: "two", title: "Two", subtitle: "", browseId: "MPRE-two")
    let calls = ShelfRequests()
    let moreCalls = ShelfRequests()
    let model = CatalogueShelfModel(request: { endpoint in
      XCTAssertEqual(endpoint.params, "exact%3D")
      if await calls.record() == 1 { throw URLError(.notConnectedToInternet) }
      return CatalogueShelfPage(items: [initial], continuation: "next")
    }, continuationRequest: { token in
      XCTAssertEqual(token, "next")
      if await moreCalls.record() == 1 { throw URLError(.networkConnectionLost) }
      return CatalogueShelfPage(items: [initial, next], continuation: "next")
    })
    let endpoint = BrowseEndpoint(id: "MPAD-artist", params: "exact%3D")
    await model.load(endpoint)
    XCTAssertNotNil(model.error)
    XCTAssertNil(model.page)
    await model.load(endpoint)
    XCTAssertNil(model.error)
    await model.loadMore()
    XCTAssertNotNil(model.moreError)
    XCTAssertEqual(model.page?.items.map(\.id), [initial.id])
    await model.loadMore()
    await model.loadMore()
    XCTAssertNil(model.moreError)
    XCTAssertEqual(model.page?.items.map(\.id), [initial.id, next.id])
    XCTAssertNil(model.page?.continuation)
    let count = await moreCalls.count
    XCTAssertEqual(count, 2)
  }
}

private actor ShelfRequests {
  private(set) var count = 0
  @discardableResult func record() -> Int { count += 1; return count }
}
