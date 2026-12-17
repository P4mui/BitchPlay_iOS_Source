import XCTest
@testable import BitchPlay

final class ArtistSongsTests: XCTestCase {
  func testFeaturedArtistReleaseUsesTheDiscographyAndDoesNotGuessTiedDates() {
    func item(_ id: String, year: Int) -> ShelfItem {
      ShelfItem(id: id, title: id, subtitle: "Single • \(year)", browseId: id)
    }
    let hello = item("MPRE-hello", year: 2026)
    let older = item("MPRE-older", year: 2025)
    let singles = HomeShelf(title: "Singles & EPs", items: [hello, older],
      moreEndpoint: BrowseEndpoint(id: "MPAD-artist", params: "singles"))
    let appearances = HomeShelf(title: "Featured on", items: [item("MPRE-unrelated", year: 2027)])
    XCTAssertEqual(ArtistReleaseSelection.featured(in: [appearances, singles])?.browseId, hello.browseId)
    let albums = HomeShelf(title: "Albums", items: [older])
    XCTAssertEqual(ArtistReleaseSelection.featured(in: [albums, singles])?.browseId, hello.browseId)
    let sameYear = HomeShelf(title: "Albums", items: [item("MPRE-same-year", year: 2026)])
    XCTAssertNil(ArtistReleaseSelection.featured(in: [sameYear, singles]),
      "A year alone cannot order releases from two different shelves")
    let unknown = HomeShelf(title: "Albums", items: [ShelfItem(id: "unknown", title: "Unknown date", subtitle: "", browseId: "MPRE-unknown")])
    XCTAssertNil(ArtistReleaseSelection.featured(in: [unknown, singles]))
    XCTAssertNil(ArtistReleaseSelection.featured(in: [appearances]))
    XCTAssertEqual(ArtistReleaseSelection.year("Album • 2026 • Artist"), 2026)
  }

  func testArtistFullSongsLinkUsesItsOwnShelfAndRetainsAlbumCredits() throws {
    func row(_ id: String, album: String = "MPRE-album") -> [String: Any] {
      func column(_ text: String, endpoint: [String: Any]? = nil) -> [String: Any] {
        var run: [String: Any] = ["text": text]
        if let endpoint { run["navigationEndpoint"] = ["browseEndpoint": endpoint] }
        return ["musicResponsiveListItemFlexColumnRenderer": ["text": ["runs": [run]]]]
      }
      let albumEndpoint: [String: Any] = ["browseId": album,
        "browseEndpointContextSupportedConfigs": ["browseEndpointContextMusicConfig": ["pageType": "MUSIC_PAGE_TYPE_ALBUM"]]]
      return ["musicResponsiveListItemRenderer": [
        "playlistItemData": ["videoId": id],
        "flexColumns": [column(id), column("123K plays"), column("Real album", endpoint: albumEndpoint)]]]
    }
    let endpoint: [String: Any] = ["browseId": "VL-full-songs", "params": "ggMCCAI%3D"]
    let root = JSON([
      "musicImmersiveHeaderRenderer": ["title": ["runs": [["text": "Reference artist"]]]],
      "contents": [
        ["musicShelfRenderer": [
          "title": ["runs": [["text": "Top songs", "navigationEndpoint": ["browseEndpoint": endpoint]]]],
          "contents": [row("selected-recording")],
          "bottomEndpoint": ["browseEndpoint": ["browseId": "VL-other-link"]]]],
        ["musicCarouselShelfRenderer": ["contents": [row("unrelated-suggestion")]]]
      ]])
    let page = InnertubeParser.detail(root, browseId: "UC-reference")
    XCTAssertEqual(page.artistSongsEndpoint, BrowseEndpoint(id: "VL-full-songs", params: "ggMCCAI%3D"))
    XCTAssertEqual(page.songs.map(\.id), ["selected-recording"])
    let song = try XCTUnwrap(page.songs.first)
    XCTAssertEqual(song.artist, "Reference artist")
    XCTAssertEqual(song.artistBrowseId, "UC-reference")
    XCTAssertEqual(song.albumBrowseId, "MPRE-album")
    XCTAssertEqual(song.albumName, "Real album")
    let playlist = InnertubeParser.detail(root, browseId: "VL-reference")
    XCTAssertNil(playlist.artistSongsEndpoint, "An album or playlist must not adopt a nested artist's full-songs link")
    let bottomOnly = JSON(["musicShelfRenderer": ["contents": [row("actual")],
      "bottomEndpoint": ["browseEndpoint": endpoint]]])
    XCTAssertEqual(InnertubeParser.detail(bottomOnly, browseId: "UC-fallback").artistSongsEndpoint,
      BrowseEndpoint(id: "VL-full-songs", params: "ggMCCAI%3D"))
  }

  @MainActor
  func testCompilationTrackKeepsItsOwnUnlinkedArtistInsteadOfTheAlbumHeader() {
    let root = JSON([
      "musicDetailHeaderRenderer": ["title": ["runs": [["text": "Compilation"]]],
        "subtitle": ["runs": [["text": "Various Artists"]]]],
      "musicPlaylistShelfRenderer": ["contents": [["musicResponsiveListItemRenderer": [
        "playlistItemData": ["videoId": "actual-recording"],
        "flexColumns": [
          ["musicResponsiveListItemFlexColumnRenderer": ["text": ["runs": [["text": "Real track"]]]]],
          ["musicResponsiveListItemFlexColumnRenderer": ["text": ["runs": [["text": "Actual performer"]]]]]
        ]]]]]])
    let page = InnertubeParser.detail(root, browseId: "MPRE-compilation")
    XCTAssertEqual(page.songs.first?.artist, "Actual performer")
    XCTAssertEqual(page.songs.first?.albumName, "Compilation")
  }

  @MainActor
  func testFullSongsPaginationKeepsExactRecordingsAndStopsARepeatedToken() async throws {
    let first = Song(videoId: "original-recording", title: "Same title", artist: "Real artist",
      albumBrowseId: "MPRE-original", isExplicit: true)
    let different = Song(videoId: "different-recording", title: "Same title", artist: "Real artist",
      albumBrowseId: "MPRE-other")
    let calls = ArtistSongsRequests()
    let model = ArtistSongsModel(request: { endpoint in
      XCTAssertEqual(endpoint, BrowseEndpoint(id: "VL-full", params: "exact%3D"))
      return DetailPage(browseId: endpoint.id, title: "Top songs", subtitle: "", kind: .playlist,
        songs: [first], sections: [], continuation: "next")
    }, continuationRequest: { token, page in
      await calls.record()
      XCTAssertEqual(token, "next")
      XCTAssertEqual(page.songs.first?.albumBrowseId, "MPRE-original")
      return ([first, different], "next")
    })
    await model.load(BrowseEndpoint(id: "VL-full", params: "exact%3D"))
    await model.loadMore()
    await model.loadMore()
    XCTAssertEqual(model.page?.songs.map(\.id), [first.id, different.id])
    XCTAssertEqual(model.page?.songs.first?.isExplicit, true)
    XCTAssertNil(model.page?.continuation)
    XCTAssertFalse(model.loadingMore)
    let count = await calls.count
    XCTAssertEqual(count, 1)
  }

  @MainActor
  func testOfflineFullSongsAndPaginationCanRetryWithoutLosingLoadedRows() async throws {
    let calls = ArtistSongsRequests()
    let moreCalls = ArtistSongsRequests()
    let song = Song(videoId: "actual", title: "Title", artist: "Artist")
    let model = ArtistSongsModel(request: { endpoint in
      if await calls.record() == 1 { throw URLError(.notConnectedToInternet) }
      return DetailPage(browseId: endpoint.id, title: "Top songs", subtitle: "", kind: .playlist,
        songs: [song], sections: [], continuation: "next")
    }, continuationRequest: { _, _ in
      if await moreCalls.record() == 1 { throw URLError(.networkConnectionLost) }
      return ([], nil)
    })
    let endpoint = BrowseEndpoint(id: "VL-full")
    await model.load(endpoint)
    XCTAssertNotNil(model.error)
    XCTAssertNil(model.page)
    await model.load(endpoint)
    XCTAssertNil(model.error)
    await model.loadMore()
    XCTAssertNotNil(model.moreError)
    XCTAssertEqual(model.page?.songs.map(\.id), [song.id])
    XCTAssertEqual(model.page?.continuation, "next")
    await model.loadMore()
    XCTAssertNil(model.moreError)
    XCTAssertNil(model.page?.continuation)
    XCTAssertEqual(model.page?.songs.map(\.id), [song.id])
  }

  @MainActor
  func testCancelledOldFullSongsResponseCannotReplaceTheReopenedPage() async throws {
    let oldStarted = expectation(description: "old request started")
    let pending = DeferredArtistSongs()
    let model = ArtistSongsModel(request: { endpoint in
      if endpoint.id == "old" {
        return await pending.load { oldStarted.fulfill() }
      }
      return DetailPage(browseId: "new", title: "New response", subtitle: "", kind: .playlist,
        songs: [], sections: [])
    })
    let old = Task { await model.load(BrowseEndpoint(id: "old")) }
    await fulfillment(of: [oldStarted], timeout: 3)
    old.cancel()
    await model.load(BrowseEndpoint(id: "new"))
    await pending.finish()
    await old.value
    XCTAssertEqual(model.page?.browseId, "new")
    XCTAssertNil(model.error)
  }
}

private actor ArtistSongsRequests {
  private(set) var count = 0
  @discardableResult func record() -> Int { count += 1; return count }
}

private actor DeferredArtistSongs {
  private var continuation: CheckedContinuation<DetailPage, Never>?
  func load(started: @Sendable () -> Void) async -> DetailPage {
    await withCheckedContinuation { continuation in
      self.continuation = continuation
      started()
    }
  }
  func finish() {
    continuation?.resume(returning: DetailPage(browseId: "old", title: "Old response", subtitle: "",
      kind: .playlist, songs: [], sections: []))
    continuation = nil
  }
}
