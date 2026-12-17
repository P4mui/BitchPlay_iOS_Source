import CoreGraphics
import XCTest

@testable import BitchPlay

@MainActor
final class SearchIdentityTests: XCTestCase {
  func testEditingQueryCancelsSearchBeforeAnotherSubmission() async throws {
    let probe = CancellationProbe()
    let state = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: state) }
    let model = AppModel(stateURL: state, searchRequest: { _, _ in
      await probe.begin()
      do { try await Task.sleep(for: .seconds(30)) }
      catch { await probe.cancel(); throw error }
      return []
    })
    model.searchQuery = "previous"
    let old = Task { await model.runSearch() }
    let deadline = ContinuousClock.now.advanced(by: .seconds(2))
    while !(await probe.started), ContinuousClock.now < deadline { await Task.yield() }
    model.searchQuery = "editing"
    await old.value
    let cancelled = await probe.cancelled
    XCTAssertTrue(cancelled)
    XCTAssertFalse(model.isCurrentSearchSubmitted)
  }

  func testSubmittingCancelsBothTypeaheadRequestsAndDeduplicatesResults() async throws {
    let completion = CancellationProbe()
    let media = CancellationProbe()
    let state = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: state) }
    let song = Song(videoId: "same", title: "Reference", artist: "Artist")
    let model = AppModel(stateURL: state, searchRequest: { query, _ in
      if query == "typing" {
        await media.begin()
        do { try await Task.sleep(for: .seconds(30)) }
        catch { await media.cancel(); throw error }
      }
      return [.song(song), .topSong(song)]
    }, suggestionsRequest: { _ in
      await completion.begin()
      do { try await Task.sleep(for: .seconds(30)) }
      catch { await completion.cancel(); throw error }
      return []
    })
    model.searchQuery = "typing"
    let old = Task { await model.updateSuggestions() }
    let deadline = ContinuousClock.now.advanced(by: .seconds(2))
    while ContinuousClock.now < deadline {
      let completionStarted = await completion.started
      let mediaStarted = await media.started
      if completionStarted && mediaStarted { break }
      await Task.yield()
    }
    model.searchQuery = "submitted"
    await model.runSearch()
    await old.value
    let completionCancelled = await completion.cancelled
    let mediaCancelled = await media.cancelled
    XCTAssertTrue(completionCancelled)
    XCTAssertTrue(mediaCancelled)
    guard case .value(let rows) = model.searchResults else { return XCTFail("Results missing") }
    XCTAssertEqual(rows.map(\.id), ["song:same"])
    XCTAssertTrue(model.typeaheadResults.isEmpty)
  }

  private actor CancellationProbe {
    var started = false
    var cancelled = false
    var starts = 0
    func begin() { started = true; starts += 1 }
    func cancel() { cancelled = true }
  }

  func testCancelingOneAddonReaderKeepsTheSharedRequestAlive() async throws {
    let transport = CancellationProbe()
    let client = try AddonSourceClient(baseURL: "https://example.test", send: { request in
      await transport.begin()
      do { try await Task.sleep(for: .milliseconds(500)) }
      catch { await transport.cancel(); throw error }
      let url = try XCTUnwrap(request.url)
      let response = try XCTUnwrap(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil))
      return (Data(#"{"id":"shared","name":"Shared"}"#.utf8), response)
    })
    let first = Task { try await client.manifest() }
    let deadline = ContinuousClock.now.advanced(by: .seconds(2))
    while !(await transport.started), ContinuousClock.now < deadline { await Task.yield() }
    let second = Task { try await client.manifest() }
    try await Task.sleep(for: .milliseconds(80))
    first.cancel()
    let manifest = try await second.value
    XCTAssertEqual(manifest.name, "Shared")
    do { _ = try await first.value; XCTFail("The canceled reader returned data") }
    catch is CancellationError {}
    let starts = await transport.starts
    let cancelled = await transport.cancelled
    XCTAssertEqual(starts, 1)
    XCTAssertFalse(cancelled)
  }

  func testChangingFilterCancelsPendingPageAndAddonTransport() async throws {
    let page = CancellationProbe()
    let addon = CancellationProbe()
    let state = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: state) }
    let source = AudioSourceConfiguration(label: "Test", baseURL: "https://example.test")
    let registry = AudioSourceRegistry(configurations: [source], makeClient: { address in
      try AddonSourceClient(baseURL: address, send: { request in
        let url = try XCTUnwrap(request.url)
        if url.lastPathComponent == "search" {
          await addon.begin()
          do { try await Task.sleep(for: .seconds(4)) }
          catch { await addon.cancel(); throw error }
        }
        let body = url.lastPathComponent == "manifest.json" ? #"{"id":"test","name":"Test"}"# : #"{"tracks":[]}"#
        return (Data(body.utf8), try XCTUnwrap(HTTPURLResponse(
          url: url, statusCode: 200, httpVersion: nil, headerFields: nil)))
      })
    })
    let model = AppModel(stateURL: state, audioSources: registry,
      searchRequest: { _, _ in SearchPage(rows: [], continuation: "page") },
      searchContinuationRequest: { _, _ in
        await page.begin()
        do { try await Task.sleep(for: .seconds(4)) }
        catch { await page.cancel(); throw error }
        return []
      })
    model.searchFilter = .songs
    model.searchQuery = "previous"
    let search = Task { await model.runSearch() }
    let deadline = ContinuousClock.now.advanced(by: .seconds(2))
    while ContinuousClock.now < deadline {
      if case .value = model.searchResults { break }
      await Task.yield()
    }
    let more = Task { await model.loadMoreSearch() }
    while ContinuousClock.now < deadline {
      let pageStarted = await page.started
      let addonStarted = await addon.started
      if pageStarted && addonStarted { break }
      await Task.yield()
    }
    model.searchFilter = .albums
    await search.value
    await more.value
    let pageCancelled = await page.cancelled
    let addonCancelled = await addon.cancelled
    XCTAssertTrue(pageCancelled)
    XCTAssertTrue(addonCancelled)
    XCTAssertFalse(model.searchLoadingMore)
    XCTAssertFalse(model.addonSearchLoading)
  }

  func testReplacingOrClearingSearchCancelsTheObsoleteRequest() async throws {
    for replacement in ["new", ""] {
      let probe = CancellationProbe()
      let state = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
      let model = AppModel(stateURL: state, searchRequest: { query, _ in
        if query == "old" {
          await probe.begin()
          do { try await Task.sleep(for: .seconds(10)) }
          catch { await probe.cancel(); throw error }
        }
        return [.song(Song(videoId: query, title: query, artist: "Reference"))]
      })
      model.searchQuery = "old"
      let old = Task { await model.runSearch() }
      let deadline = ContinuousClock.now.advanced(by: .seconds(2))
      while !(await probe.started), ContinuousClock.now < deadline {
        try await Task.sleep(for: .milliseconds(5))
      }
      let started = await probe.started
      XCTAssertTrue(started)
      model.searchQuery = replacement
      await model.runSearch()
      await old.value
      let cancelled = await probe.cancelled
      XCTAssertTrue(cancelled, "The obsolete request must stop, rather than only discard its result")
    }
  }

  func testMixedSearchKeepsPromotedRecordingAndBrowseTypes() {
    let root = JSON([
      "contents": [
        [
          "musicCardShelfRenderer": [
            "onTap": ["watchEndpoint": ["videoId": "original"]],
            "title": ["runs": [["text": "Reference song"]]],
            "subtitle": ["runs": [["text": "Song • Original artist • 3:22"]]],
          ]
        ],
        [
          "musicTwoRowItemRenderer": [
            "navigationEndpoint": ["browseEndpoint": ["browseId": "UCartist"]],
            "title": ["runs": [["text": "Original artist"]]],
          ]
        ],
      ]
    ])
    let rows = InnertubeParser.search(root, filter: .all)
    guard case .topSong(let song) = rows.first else { return XCTFail("Promoted recording missing") }
    XCTAssertEqual(song.videoId, "original")
    XCTAssertEqual(song.artist, "Original artist")
    XCTAssertEqual(song.durationSeconds, 202)
    guard case .browse(let artist) = rows.last else { return XCTFail("Artist missing") }
    XCTAssertEqual(artist.kind, .artist)
    XCTAssertNil(SearchFilter.all.params)
    XCTAssertEqual(
      SearchFilter.allCases.map(\.rawValue),
      ["All", "Songs", "Videos", "Albums", "Artists", "Playlists"])
  }

  func testPaginationDeduplicatesAndIgnoresOldQueryPages() async throws {
    let state = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: state) }
    let first = Song(videoId: "first", title: "First", artist: "Reference")
    let second = Song(videoId: "second", title: "Second", artist: "Reference")
    let model = AppModel(
      stateURL: state,
      searchRequest: { query, _ in
        SearchPage(
          rows: [.song(Song(videoId: query, title: query, artist: "Reference"))],
          continuation: "page")
      },
      searchContinuationRequest: { _, _ in
        try await Task.sleep(for: .milliseconds(80))
        return SearchPage(rows: [.song(first), .song(second)], continuation: "page")
      })
    model.searchQuery = "first"
    await model.runSearch()
    await model.loadMoreSearch()
    guard case .value(let rows) = model.searchResults else { return XCTFail("Missing results") }
    XCTAssertEqual(rows.compactMap(\.track).map(\.id), ["first", "second"])
    model.searchQuery = "first"
    await model.runSearch()
    let oldPage = Task { await model.loadMoreSearch() }
    try await Task.sleep(for: .milliseconds(10))
    model.searchQuery = "replacement"
    await model.runSearch()
    await oldPage.value
    guard case .value(let replacement) = model.searchResults else {
      return XCTFail("Missing results")
    }
    XCTAssertEqual(replacement.compactMap(\.track).map(\.id), ["replacement"])
    XCTAssertFalse(model.searchLoadingMore)
  }

  func testArtistCardCreditsItsOwnSongsWithoutCreditingOtherCards() {
    let root = JSON([
      "musicCardShelfRenderer": [
        "onTap": [
          "browseEndpoint": [
            "browseId": "UCowner",
            "browseEndpointContextSupportedConfigs": [
              "browseEndpointContextMusicConfig": ["pageType": "MUSIC_PAGE_TYPE_ARTIST"]
            ],
          ]
        ],
        "title": ["runs": [["text": "Card artist"]]],
        "contents": [
          [
            "musicResponsiveListItemRenderer": [
              "playlistItemData": ["videoId": "owned-track"],
              "flexColumns": [
                [
                  "musicResponsiveListItemFlexColumnRenderer": [
                    "text": ["runs": [["text": "Owned song"]]]
                  ]
                ],
                [
                  "musicResponsiveListItemFlexColumnRenderer": [
                    "text": ["runs": [["text": "Song • 3:16"]]]
                  ]
                ],
              ],
            ]
          ]
        ],
      ]
    ])
    let rows = InnertubeParser.search(root, filter: .all)
    let song = rows.compactMap(\.track).first
    XCTAssertEqual(song?.artist, "Card artist")
    XCTAssertEqual(song?.artistBrowseId, "UCowner")
    XCTAssertEqual(song?.durationSeconds, 196)
  }

  func testArtistCreditsKeepUnlinkedCollaboratorsInTheirOwnSegment() {
    let runs = JSON([
      ["text": "Song"], ["text": " • "],
      [
        "text": "Matt Johnson",
        "navigationEndpoint": [
          "browseEndpoint": [
            "browseId": "UCmatt",
            "browseEndpointContextSupportedConfigs": [
              "browseEndpointContextMusicConfig": ["pageType": "MUSIC_PAGE_TYPE_ARTIST"]
            ],
          ]
        ],
      ],
      ["text": " & "], ["text": "Jae Hall"], ["text": " • "],
      ["text": "Acoustic album"], ["text": " • "], ["text": "2:54"],
    ]).array!
    XCTAssertEqual(InnertubeParser.artistNamesFromRuns(runs), "Matt Johnson, Jae Hall")
    XCTAssertNil(InnertubeParser.artistNamesFromRuns(JSON([["text": "Song • 3:16"]]).array!))
  }

  func testLyricsRecordingIdentityIncludesEnrichedMetadataButNotArtwork() {
    let initial = Song(videoId: "same", title: "Blinding Lights", artist: "The Weeknd")
    var updated = initial
    updated.durationText = "3:22"
    XCTAssertNotEqual(initial.lyricsRecordingKey, updated.lyricsRecordingKey)
    let timed = updated
    updated.albumName = "After Hours"
    XCTAssertNotEqual(timed.lyricsRecordingKey, updated.lyricsRecordingKey)
    let credited = updated
    updated.artist = "The Weeknd, ROSALÍA"
    XCTAssertNotEqual(credited.lyricsRecordingKey, updated.lyricsRecordingKey)
    let recording = updated.lyricsRecordingKey
    updated.thumbnailURL = URL(string: "https://example.com/art.jpg")
    XCTAssertEqual(recording, updated.lyricsRecordingKey)
  }

  func testImmersiveArtworkFadesThroughTheCaptionOnBothDuoDisplays() {
    let outer = CanvasGeometry.immersiveFade(sourceBottom: 680, captionTop: 410, height: 760)
    let inner = CanvasGeometry.immersiveFade(sourceBottom: 385, captionTop: 297, height: 512)
    for (stops, caption) in [(outer, 410.0 / 760), (inner, 297.0 / 512)] {
      XCTAssertEqual(stops.map(\.location), stops.map(\.location).sorted())
      XCTAssertLessThan(stops[0].location, caption - 0.2)
      XCTAssertEqual(stops[3].location, caption, accuracy: 0.001)
      XCTAssertGreaterThan(stops[4].location, caption + 0.15)
    }
    let shortCover = CanvasGeometry.immersiveFade(sourceBottom: 325, captionTop: 410, height: 760)
    XCTAssertEqual(shortCover[4].location * 760, 325, accuracy: 0.001)
    XCTAssertEqual(shortCover[3].location, shortCover[4].location)
  }

  func testWidePortraitTransportFitsTheFoldedScreenWithoutAffectingTallPhones() {
    XCTAssertTrue(MusicDisplayLayout.usesWidePortraitTransport(size: CGSize(width: 466, height: 678)))
    XCTAssertFalse(MusicDisplayLayout.usesWidePortraitTransport(size: CGSize(width: 440, height: 956)))
    XCTAssertFalse(MusicDisplayLayout.usesWidePortraitTransport(size: CGSize(width: 669, height: 951)))
    XCTAssertFalse(MusicDisplayLayout.usesWidePortraitTransport(size: CGSize(width: 951, height: 669)))
  }

  func testStackedPlayerRecognizesTheHorizontalHinge() {
    XCTAssertTrue(MusicDisplayLayout.spansAcrossPlayer(
      CGRect(x: 0, y: 334, width: 951, height: 12), width: 951))
    XCTAssertFalse(MusicDisplayLayout.spansAcrossPlayer(
      CGRect(x: 470, y: 0, width: 12, height: 669), width: 951))
    XCTAssertFalse(MusicDisplayLayout.spansAcrossPlayer(
      CGRect(x: 0, y: 334, width: 100, height: 12), width: 951))
  }

  func testCanvasSamplingUsesDisplayedCropAndKeepsPortraitAspect() {
    let wide = CanvasGeometry.sampleRect(
      source: CGSize(width: 1920, height: 1080),
      viewport: CGSize(width: 400, height: 500), fitPortrait: true)
    XCTAssertEqual(wide.width, 864, accuracy: 0.001)
    XCTAssertEqual(wide.minX, 528, accuracy: 0.001)
    XCTAssertEqual(wide.height, 1080)
    let portrait = CGSize(width: 1080, height: 1920)
    XCTAssertEqual(
      CanvasGeometry.sampleRect(
        source: portrait,
        viewport: CGSize(width: 400, height: 800), fitPortrait: true),
      CGRect(origin: .zero, size: portrait))
    let square = CanvasGeometry.sampleRect(
      source: portrait,
      viewport: CGSize(width: 300, height: 300), fitPortrait: false)
    XCTAssertEqual(square.width, 1080)
    XCTAssertEqual(square.height, 1080)
    XCTAssertEqual(square.minY, 420)
  }

  func testPlayerMarqueeUsesAndroidSpeedGapRestAndArtistDelay() {
    XCTAssertEqual(PlayerMarqueeText.offset(at: 1, textWidth: 212, startDelay: 0), 26)
    XCTAssertEqual(PlayerMarqueeText.offset(at: 9, textWidth: 212, startDelay: 0), 234)
    XCTAssertEqual(PlayerMarqueeText.offset(at: 10, textWidth: 212, startDelay: 0), 0)
    XCTAssertEqual(PlayerMarqueeText.offset(at: 14, textWidth: 212, startDelay: 0), 0)
    XCTAssertEqual(PlayerMarqueeText.offset(at: 16, textWidth: 212, startDelay: 0), 26)
    XCTAssertEqual(PlayerMarqueeText.offset(at: 2, textWidth: 212, startDelay: 3), 0)
    XCTAssertEqual(PlayerMarqueeText.offset(at: 4, textWidth: 212, startDelay: 3), 26)
  }

  func testRecentSearchesPersistDeduplicateAndRespectAndroidLimit() {
    let state = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: state) }
    let model = AppModel(stateURL: state)
    for index in 0..<25 { model.recordSearch(query: "Query \(index)") }
    XCTAssertEqual(model.searchHistory.count, 20)
    model.recordSearch(query: "QUERY 20")
    XCTAssertEqual(model.searchHistory.count, 20)
    XCTAssertEqual(model.searchHistory.first?.query, "QUERY 20")
    let restored = AppModel(stateURL: state)
    XCTAssertEqual(restored.searchHistory, model.searchHistory)
    restored.removeSearchHistory("q:query 20")
    XCTAssertEqual(restored.searchHistory.count, 19)
    restored.clearSearchHistory()
    XCTAssertTrue(AppModel(stateURL: state).searchHistory.isEmpty)
  }

  func testLateSearchCannotReplaceTheLatestQueryOrFilter() async throws {
    let state = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let model = AppModel(
      stateURL: state,
      searchRequest: { query, filter in
        try await Task.sleep(for: .milliseconds(query == "old" ? 180 : 20))
        return [.song(Song(videoId: query + filter.rawValue, title: query, artist: "Reference"))]
      })
    model.searchQuery = "old"
    let old = Task { await model.runSearch() }
    try await Task.sleep(for: .milliseconds(15))
    model.searchQuery = "new"
    model.searchFilter = .videos
    await model.runSearch()
    await old.value
    guard case .value(let rows) = model.searchResults,
      case .song(let song) = rows.first
    else { return XCTFail("Missing latest results") }
    XCTAssertEqual(song.videoId, "newVideos")
  }

  func testClearingSearchInvalidatesAnInFlightResult() async throws {
    let state = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let model = AppModel(
      stateURL: state,
      searchRequest: { _, _ in
        try await Task.sleep(for: .milliseconds(100))
        return [.song(Song(videoId: "old", title: "Old result", artist: "Reference"))]
      })
    model.searchQuery = "old"
    let old = Task { await model.runSearch() }
    try await Task.sleep(for: .milliseconds(15))
    model.searchQuery = ""
    await model.runSearch()
    await old.value
    guard case .idle = model.searchResults else { return XCTFail("Cleared search was replaced") }
  }
}
