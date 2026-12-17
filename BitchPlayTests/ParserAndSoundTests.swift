import AVFoundation
import BitchPlayAudioCore
import SwiftUI
import UIKit
import XCTest
import WebKit
import Security

@testable import BitchPlay

final class ParserAndSoundTests: XCTestCase {
  @MainActor
  func testBlackAndWhiteAccentsStayReadableAcrossThemeChanges() {
    let light = UITraitCollection(userInterfaceStyle: .light)
    let dark = UITraitCollection(userInterfaceStyle: .dark)
    let black = AppAccentColor(red: 0, green: 0, blue: 0)
    let white = AppAccentColor(red: 1, green: 1, blue: 1)
    for selected in [black, white] {
      let tint = selected.readableUIColor
      let fillContent = selected.readableFillContentUIColor
      XCTAssertEqual(AppAccentColor(color: Color(uiColor: tint.resolvedColor(with: light))), black)
      XCTAssertEqual(AppAccentColor(color: Color(uiColor: tint.resolvedColor(with: dark))), white)
      XCTAssertEqual(AppAccentColor(color: Color(uiColor: fillContent.resolvedColor(with: light))), white)
      XCTAssertEqual(AppAccentColor(color: Color(uiColor: fillContent.resolvedColor(with: dark))), black)
    }
    let blue = AppAccentColor(red: 0, green: 0, blue: 1)
    XCTAssertEqual(AppAccentColor(color: Color(uiColor: blue.readableUIColor.resolvedColor(with: light))), blue)
  }

  func testDuoControlTintUsesTheArtworkAndStaysLegible() {
    let dark = [SIMD3<Double>(repeating: 0.08)]
    let bright = [SIMD3<Double>(repeating: 0.9)]
    let red = SIMD3<Double>(1, 0, 0)
    let blue = SIMD3<Double>(0, 0, 1)
    let redOnDark = PlayerBackdropPalette.readableControlColor(tint: red, backgrounds: dark)
    let blueOnDark = PlayerBackdropPalette.readableControlColor(tint: blue, backgrounds: dark)
    XCTAssertGreaterThan(redOnDark.x, redOnDark.z)
    XCTAssertGreaterThan(blueOnDark.z, blueOnDark.x)
    XCTAssertLessThan(PlayerBackdropPalette.readableControlColor(tint: blue, backgrounds: bright).z, 0.3)
  }

  func testImmersiveShadeUsesASuitableControlTintForBrightArtwork() {
    let colors = PlayerControlColors(tint: SIMD3(0.94, 0.65, 0.64),
      backgrounds: [SIMD3(0.64, 0.58, 0.56), SIMD3(0.55, 0.49, 0.47)])
    XCTAssertLessThan(PlayerBackdropPalette.luma(colors.artwork), 0.2)
    XCTAssertGreaterThan(PlayerBackdropPalette.luma(colors.immersive), 0.8)
    XCTAssertGreaterThan(colors.immersive.x, colors.immersive.z)
  }

  func testImmersiveArtworkRetainsDarkColorsBehindCredits() {
    let background = [SIMD3(0.25, 0.06, 0.04)]
    let dark = PlayerControlColors(tint: background[0], backgrounds: background, captionHighlight: 0.32)
    let bright = PlayerControlColors(tint: background[0], backgrounds: background, captionHighlight: 0.90)
    XCTAssertGreaterThan(dark.artworkVisibilityAtCaption, 0.8)
    XCTAssertEqual(bright.artworkVisibilityAtCaption, 0.16, accuracy: 0.001)
    XCTAssertEqual(dark.immersive, bright.immersive)
  }

  func testLightNeutralArtworkUsesReadableWhiteControlsOverADarkerLowerField() throws {
    let image = UIGraphicsImageRenderer(size: CGSize(width: 24, height: 24)).image { output in
      UIColor(white: 0.94, alpha: 1).setFill()
      output.fill(CGRect(x: 0, y: 0, width: 24, height: 24))
      UIColor(red: 0.28, green: 0.78, blue: 0.86, alpha: 1).setFill()
      output.fill(CGRect(x: 9, y: 0, width: 2, height: 24))
    }
    let palette = try XCTUnwrap(PlayerBackdropPalette(image))
    XCTAssertGreaterThan(PlayerBackdropPalette.luma(palette.colors[0]), 0.46)
    XCTAssertLessThan(PlayerBackdropPalette.luma(try XCTUnwrap(palette.colors.last)), 0.35)
    XCTAssertGreaterThan(PlayerBackdropPalette.luma(palette.controlColors.artwork), 0.88)
  }

  func testLoginNavigationRejectsExternalAppSchemes() {
    for scheme in ["ytmusic://", "youtube://", "vnd.youtube://", "intent://", "itms-apps://"] {
      XCTAssertFalse(LoginWebView.allowsLoginNavigation(URL(string: scheme + "music.youtube.com")))
    }
    XCTAssertTrue(LoginWebView.allowsLoginNavigation(URL(string: "https://music.youtube.com/")))
    XCTAssertTrue(LoginWebView.allowsLoginNavigation(URL(string: "https://accounts.google.com/")))
    XCTAssertTrue(LoginWebView.allowsLoginNavigation(URL(string: "about:blank")))
    XCTAssertFalse(LoginWebView.allowsLoginNavigation(URL(string: "http://music.youtube.com/")))
  }

  func testLibraryAlbumRouteSurvivesCatalogueChanges() {
    let initial = LibraryCollectionRecord(id: "album", kind: .album, title: "Album",
      artist: "Artist", songIDs: ["one"], addedAt: .now)
    var refreshed = initial
    refreshed.songIDs.append("two")
    refreshed.browseID = "MPREb-new"
    XCTAssertEqual(LibraryDestination(.collection(initial)), LibraryDestination(.collection(refreshed)))
    XCTAssertNotEqual(LibraryDestination(.collection(initial)), LibraryDestination(.collection(initial), importsOnly: true))
  }

  func testCatalogueDestinationKeepsItsIdentityWhileThePreviewLoads() {
    let album = DetailPage(browseId: "MPREb-stable", title: "Album", subtitle: "Artist",
      thumbnailURL: nil, kind: .album, songs: [], sections: [], description: nil)
    let initial = CatalogueDestination(id: album.browseId)
    let loaded = CatalogueDestination(id: album.browseId, preview: album)
    XCTAssertEqual(initial, loaded)
    XCTAssertEqual(Set([initial, loaded]).count, 1)
    XCTAssertNotEqual(initial, CatalogueDestination(id: "MPREb-other"))
  }

  func testCatalogueVisitorBelongsToTheCurrentSession() async throws {
    let visitorA = "Cg" + String(repeating: "A", count: 48)
    let visitorB = "Cg" + String(repeating: "B", count: 48)
    func client(_ visitor: String) -> InnertubeClient {
      InnertubeClient(requestData: { request in
        let payload = Data((")]}'\n[[\"" + visitor + "\"]]").utf8)
        return (payload, HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
      })
    }
    let first = client(visitorA)
    let second = client(visitorB)
    let valueA = try await first.ensureVisitorData()
    let valueB = try await second.ensureVisitorData()
    let repeated = try await first.ensureVisitorData()
    XCTAssertEqual(valueA, visitorA)
    XCTAssertEqual(valueB, visitorB)
    XCTAssertEqual(repeated, visitorA)
  }

  func testLoginBrowserCompatibilityProfileIsRestrictedToSecureMusicPages() {
    XCTAssertNil(LoginWebView.musicPageUserAgent(for: URL(string: "https://accounts.google.com/ServiceLogin")))
    XCTAssertNil(LoginWebView.musicPageUserAgent(for: URL(string: "https://music.youtube.com.example.org")))
    XCTAssertNil(LoginWebView.musicPageUserAgent(for: URL(string: "http://music.youtube.com")))
    let music = URL(string: "https://music.youtube.com/library")
    XCTAssertTrue(LoginWebView.isMusicPage(music))
    XCTAssertNil(LoginWebView.musicPageUserAgent(for: music, idiom: .pad))
    XCTAssertFalse(LoginWebView.isMusicPage(URL(string: "https://music.youtube.com.example.org")))
    let profile = LoginWebView.musicPageUserAgent(for: URL(string: "https://music.youtube.com/library"))
    XCTAssertTrue(profile?.contains("Safari/") == true)
    XCTAssertTrue(profile?.contains("Version/") == true)
    XCTAssertFalse(profile?.contains("Chrome/") == true)
  }

  func testTabletLoginRecognizesTheYouTubeMusicBrowserRejectionInFrenchAndEnglish() {
    XCTAssertTrue(LoginWebView.musicPageRejectsBrowser(
      "Désolé, YouTube Music n’est pas optimisé pour votre navigateur."))
    XCTAssertTrue(LoginWebView.musicPageRejectsBrowser(
      "Sorry, YouTube Music is not optimized for your browser."))
    XCTAssertFalse(LoginWebView.musicPageRejectsBrowser("Sign in to YouTube Music"))
    XCTAssertFalse(LoginWebView.musicPageRejectsBrowser("Use your browser to continue"))
  }

  func testChangingTracksCancelsAnUnneededNativeResolution() async throws {
    let resolving = expectation(description: "Native resolver started")
    let cancelled = expectation(description: "Native resolver was cancelled")
    let client = InnertubeClient(requestData: { request in
      let payload = Data(")]}'\n[]".utf8)
      return (payload, HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
    }, resolveAudio: { _, _ in
      resolving.fulfill()
      do { try await Task.sleep(for: .seconds(4)) }
      catch {
        cancelled.fulfill()
        throw error
      }
      throw NetworkError.noAudio
    })
    let first = Task { try await client.stream(for: "discarded-recording") }
    await fulfillment(of: [resolving], timeout: 2)
    first.cancel()
    await fulfillment(of: [cancelled], timeout: 2)
    do {
      _ = try await first.value
      XCTFail("Changing the track must cancel the outstanding audio resolution")
    } catch is CancellationError {}
  }

  func testCatalogueVisitorRequestsShareOneBootstrapDuringColdStart() async throws {
    let requests = CatalogueRequestProbe()
    let visitor = "Cg" + String(repeating: "A", count: 48)
    let client = InnertubeClient(requestData: { request in
      await requests.record(request)
      try await Task.sleep(for: .milliseconds(50))
      let payload = Data((")]}'\n[[\"" + visitor + "\"]]").utf8)
      return (payload, HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
    })
    async let prewarm = client.ensureVisitorData()
    async let playback = client.ensureVisitorData()
    async let download = client.ensureVisitorData()
    let tokens = try await [prewarm, playback, download]
    XCTAssertEqual(tokens, [visitor, visitor, visitor])
    let count = await requests.requests.count
    XCTAssertEqual(count, 1)
  }

  @MainActor
  func testYouTubeMusicReturnWaitsForSessionToBecomeReadyAndCompletesAutomatically() async throws {
    let identityReady = expectation(description: "Signed-in Music page")
    let captured = expectation(description: "Automatic session after the Music page returns")
    var failures = 0
    var started = 0
    let bridge = LoginWebView(captureRequest: 0, pageReady: { ready in
      if ready { identityReady.fulfill() }
    }, captureStarted: { started += 1 }, completed: { session in
      guard let session else { failures += 1; return }
      XCTAssertEqual(session.identity.authUser, "0")
      XCTAssertTrue(session.canSignRequests)
      captured.fulfill()
    })
    let coordinator = bridge.makeCoordinator()
    let config = WKWebViewConfiguration()
    config.websiteDataStore = .nonPersistent()
    config.defaultWebpagePreferences.preferredContentMode = .mobile
    let view = TabletLoginFixtureWebView(frame: .zero, configuration: config)
    view.navigationDelegate = coordinator
    defer {
      coordinator.automaticCapture?.cancel()
      view.navigationDelegate = nil
    }
    let origin = try XCTUnwrap(URL(string: "https://music.youtube.com/"))
    let html = """
      <script>
      window.ytcfg = { get: key => ({ LOGGED_IN: true, SESSION_INDEX: 0 })[key] };
      </script>
      """
    view.loadHTMLString(html, baseURL: origin)
    await fulfillment(of: [identityReady], timeout: 5)
    try await Task.sleep(for: .milliseconds(650))
    XCTAssertEqual(failures, 0)
    XCTAssertEqual(started, 0)
    let signingCookie = try XCTUnwrap(HTTPCookie(properties: [
      .name: "SAPISID", .value: "test-session", .domain: "music.youtube.com", .path: "/", .secure: "TRUE",
    ]))
    await config.websiteDataStore.httpCookieStore.setCookie(signingCookie)
    await fulfillment(of: [captured], timeout: 5)
    XCTAssertEqual(failures, 0)
    XCTAssertEqual(started, 1)
  }

  @MainActor
  func testTabletMusicBrowserWarningRetriesOnceAndCapturesTheReturnedSession() async throws {
    let captured = expectation(description: "Session captured after retry")
    let bridge = LoginWebView(captureRequest: 0, pageReady: { _ in },
      pageFailed: { XCTFail($0) }, completed: { session in
        XCTAssertTrue(session?.canSignRequests == true)
        captured.fulfill()
      })
    let coordinator = bridge.makeCoordinator()
    let config = WKWebViewConfiguration()
    config.websiteDataStore = .nonPersistent()
    let view = TabletLoginFixtureWebView(frame: .zero, configuration: config)
    view.navigationDelegate = coordinator
    defer {
      coordinator.automaticCapture?.cancel()
      view.navigationDelegate = nil
      view.onLoad = nil
    }
    let origin = try XCTUnwrap(URL(string: "https://music.youtube.com/"))
    let cookie = try XCTUnwrap(HTTPCookie(properties: [
      .name: "SAPISID", .value: "test-session", .domain: "music.youtube.com", .path: "/", .secure: "TRUE",
    ]))
    await config.websiteDataStore.httpCookieStore.setCookie(cookie)
    var retries = 0
    view.onLoad = { [weak view] request in
      retries += 1
      XCTAssertEqual(request.url, origin)
      XCTAssertEqual(request.cachePolicy, .reloadIgnoringLocalCacheData)
      return view?.loadHTMLString("""
        <script>window.ytcfg = { get: key => ({ LOGGED_IN: true, SESSION_INDEX: 0 })[key] };</script>
        """, baseURL: origin)
    }
    view.loadHTMLString("<p>Désolé, YouTube Music n’est pas optimisé pour votre navigateur.</p>", baseURL: origin)
    await fulfillment(of: [captured], timeout: 10)
    XCTAssertEqual(retries, 1)
  }

  private func requireLiveAccountTest() throws {
    let marker = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
      .appendingPathComponent("account-sync-live-tests.enabled")
    guard FileManager.default.fileExists(atPath: marker.path) else {
      throw XCTSkip("Live account tests must be enabled explicitly on the validation simulator")
    }
  }
  func testLibraryFallbackUsesCanonicalMetadataAndOnlyTheExactRecording() async throws {
    let calls = CatalogueRequestProbe()
    let next = Data("{\"playlistPanelVideoRenderer\":{\"videoId\":\"exact\",\"title\":{\"simpleText\":\"Localized display title\"}}}".utf8)
    let search: [String: Any] = ["items": [
      ["musicResponsiveListItemRenderer": ["playlistItemData": ["videoId": "wrong"],
        "menuServiceItemRenderer": ["icon": ["iconType": "BOOKMARK_BORDER"],
          "serviceEndpoint": ["feedbackEndpoint": ["feedbackToken": "wrong-token"]]]]],
      ["musicResponsiveListItemRenderer": ["playlistItemData": ["videoId": "exact"],
        "toggleMenuServiceItemRenderer": ["defaultIcon": ["iconType": "BOOKMARK_BORDER"],
          "defaultServiceEndpoint": ["feedbackEndpoint": ["feedbackToken": "right-token"]]]]]
    ]]
    let searchData = try JSONSerialization.data(withJSONObject: search)
    let client = InnertubeClient(requestData: { request in
      await calls.record(request)
      let data = request.url!.lastPathComponent == "next" ? next
        : request.url!.lastPathComponent == "search" ? searchData : Data("{}".utf8)
      return (data, HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
    }, sessionCookie: { "SAPISID=fixture" })
    try await MusicRepository(api: client).setAccountLibrarySong("exact", saved: true,
      searchQuery: "Canonical title Canonical artist")
    let requests = await calls.requests
    XCTAssertEqual(requests.map { $0.url!.lastPathComponent }, ["next", "search", "feedback"])
    let query = try JSONSerialization.jsonObject(with: XCTUnwrap(requests[1].httpBody)) as? [String: Any]
    XCTAssertEqual(query?["query"] as? String, "Canonical title Canonical artist")
    XCTAssertEqual(requests[1].value(forHTTPHeaderField: "Cookie"), "SAPISID=fixture")
    let feedback = try JSONSerialization.jsonObject(with: XCTUnwrap(requests[2].httpBody)) as? [String: Any]
    XCTAssertEqual(feedback?["feedbackTokens"] as? [String], ["right-token"])
  }

  func testLibraryActionsIgnoreIncompleteDuplicateRowsAndUnrelatedFeedback() {
    let root = JSON(["rows": [
      ["playlistPanelVideoRenderer": ["videoId": "target"]],
      ["playlistPanelVideoRenderer": ["videoId": "another", "toggleMenuServiceItemRenderer": [
        "defaultIcon": ["iconType": "BOOKMARK"],
        "defaultServiceEndpoint": ["feedbackEndpoint": ["feedbackToken": "wrong-song"]]]]],
      ["playlistPanelVideoRenderer": ["videoId": "target", "menu": ["items": [
        ["toggleMenuServiceItemRenderer": ["defaultIcon": ["iconType": "FAVORITE"],
          "defaultServiceEndpoint": ["feedbackEndpoint": ["feedbackToken": "wrong-action"]]]],
        ["toggleMenuServiceItemRenderer": ["defaultIcon": ["iconType": "BOOKMARK_BORDER"],
          "defaultServiceEndpoint": ["feedbackEndpoint": ["feedbackToken": "correct-action"]]]]
      ]]]]
    ]])
    let action = AccountSongLibraryAction.parse(root, videoID: "target")
    XCTAssertEqual(action?.saved, false)
    XCTAssertEqual(action?.token, "correct-action")
    XCTAssertNil(AccountSongLibraryAction.parse(root, videoID: "absent"))
  }

  func testAccountLibraryMissingActionsCompareCatalogueRecordings() async throws {
    try requireLiveAccountTest()
    guard YouTubeAccountSession.launchSession?.canSignRequests == true else { throw XCTSkip("Connected account required") }
    let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    let source = documents.appendingPathComponent("account-sync-import.json")
    guard FileManager.default.fileExists(atPath: source.path) else { throw XCTSkip("Import fixture required") }
    let archive = try LibraryTransferArchive.decode(Data(contentsOf: source))
    let state = try JSONSerialization.jsonObject(with: Data(contentsOf: documents.appendingPathComponent("account-sync-validation.json"))) as? [String: Any]
    let journal = state?["accountSyncJournal"] as? [String: Any]
    let pending = journal?["pendingSongs"] as? [String: [String: Any]] ?? [:]
    let ids = Set(pending.filter { $0.value["lastError"] is String }.keys)
    for record in archive.library?.songs ?? [] where ids.contains(record.id) {
      let root = try await InnertubeClient.shared.next(record.id)
      let action = AccountSongLibraryAction.parse(root, videoID: record.id)
      if action == nil {
        for row in root.values(named: "playlistPanelVideoRenderer") where row["videoId"]?.string == record.id {
          let kinds = row.values(named: "menuRenderer").flatMap { $0["items"]?.array ?? [] }
            .flatMap { $0.object?.keys.sorted() ?? [] }
          let service = row.values(named: "menuServiceItemRenderer").map {
            ($0["icon"]?["iconType"]?.string ?? "none") + ":" + ($0["serviceEndpoint"]?.object?.keys.sorted().joined(separator: ",") ?? "none")
          }
          print("Library unavailable schema: id=\(record.id) icons=\(row.values(named: "iconType").compactMap(\.string)) renderers=\(kinds) services=\(service)")
        }
      }
      let searched = try await InnertubeClient.shared.librarySongActions(query: record.song.title + " " + record.song.artist)
      let searchAction = AccountSongLibraryAction.parse(searched, videoID: record.id)
      print("Library exact lookup: id=\(record.id) action=\(searchAction != nil)")
      let exact = searched.values(named: "musicResponsiveListItemRenderer").filter {
        $0["playlistItemData"]?["videoId"]?.string == record.id
          || $0["overlay"]?.values(named: "watchEndpoint").first?["videoId"]?.string == record.id
      }
      print("Library recording type: id=\(record.id) types=\(exact.flatMap { $0.values(named: "musicVideoType").compactMap(\.string) })")
    }
  }

  @MainActor
  func testFullRequestedLibraryImportSynchronizesToConnectedAccount() async throws {
    try requireLiveAccountTest()
    guard YouTubeAccountSession.launchSession?.canSignRequests == true else {
      throw XCTSkip("A connected simulator account is required")
    }
    let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    let source = documents.appendingPathComponent("account-sync-import.json")
    guard FileManager.default.fileExists(atPath: source.path) else {
      throw XCTSkip("The user-authorized full import fixture must be staged explicitly")
    }
    let state = documents.appendingPathComponent("account-sync-validation.json")
    let original = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
      .appendingPathComponent("bitchplay-state.json")
    if !FileManager.default.fileExists(atPath: state.path), FileManager.default.fileExists(atPath: original.path) {
      try FileManager.default.copyItem(at: original, to: state)
    }
    let data = try Data(contentsOf: source)
    let plan = try await LibraryImportPlan.prepare(data)
    let app = AppModel(stateURL: state, scrobblePreferences: nil, automaticallySyncLocalLibrary: true)
    try await app.importLibraryInBackground(plan)
    print("Full account import: local library=\(app.musicLibrary.songs.count), playlists=\(app.playlists.count)")
    await app.synchronizeAccountChanges()
    print("Full account import: unsent songs=\(app.accountSyncPendingSongCount), song error=\(app.accountLibraryError ?? "none"), playlist error=\(app.accountPlaylistsError ?? "none")")
    XCTAssertEqual(app.accountSyncPendingSongCount, 0)
    XCTAssertNil(app.accountLibraryError)
    XCTAssertNil(app.accountPlaylistsError)
    let remote = try await MusicRepository.shared.accountLibrarySongs()
    let wanted = Set(plan.songs.filter(\.isYouTube).map(\.id))
    let missing = wanted.subtracting(remote.songs.map(\.id))
    print("Full account verification: missing library tracks=\(missing.count)")
    XCTAssertTrue(missing.isEmpty)
    let remotePlaylists = try await MusicRepository.shared.accountPlaylists()
    for local in app.playlists where local.songs.allSatisfy(\.isYouTube) {
      guard let id = local.accountPlaylistID else {
        XCTFail("Playlist was not linked: " + local.name)
        continue
      }
      XCTAssertTrue(remotePlaylists.contains { $0.id == id && $0.title == local.name })
      let contents = try await AccountPlaylistOperations.live.contents(id)
      XCTAssertEqual(contents.map(\.id), local.songs.map(\.id), "Playlist order: " + local.name)
    }
    app.invalidateAccountSession()
  }

  @MainActor
  func testConnectedAccountPlaylistRoundTrip() async throws {
    try requireLiveAccountTest()
    guard YouTubeAccountSession.launchSession?.canSignRequests == true else {
      throw XCTSkip("A connected simulator account is required")
    }
    let repository = MusicRepository.shared
    _ = try await repository.account()
    let baseline = try await repository.accountPlaylists()
    let library = try await repository.accountLibrarySongs()
    print("Account validation: playlists=\(baseline.count), library songs=\(library.songs.count)")
    guard let song = library.songs.first?.song else {
      throw XCTSkip("The account needs one library song for this limited test")
    }
    let name = "BitchPlay sync test " + String(UUID().uuidString.prefix(8))
    let createdID = try await repository.createPlaylist(name, songs: [song])
    let id = try XCTUnwrap(createdID)
    do {
      var visible = false
      var contents: [Song] = []
      for _ in 0..<5 {
        let playlists = try await repository.accountPlaylists()
        visible = playlists.contains { PlaylistEditRequest.rawID($0.id) == PlaylistEditRequest.rawID(id) }
        contents = try await repository.detail("VL" + PlaylistEditRequest.rawID(id)).songs
        if visible && contents.map(\.id) == [song.id] { break }
        try await Task.sleep(for: .seconds(1))
      }
      XCTAssertTrue(visible)
      XCTAssertEqual(contents.map(\.id), [song.id])
      try await repository.renamePlaylist(id, title: name + " verified")
      let app = AppModel(stateURL: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString),
        scrobblePreferences: nil)
      for _ in 0..<5 {
        await app.loadAccountPlaylists(force: true)
        if app.accountPlaylists.contains(where: { $0.title == name + " verified" }) { break }
        try await Task.sleep(for: .seconds(1))
      }
      XCTAssertTrue(app.accountPlaylists.contains { $0.title == name + " verified" })
    } catch {
      try await repository.deletePlaylist(id)
      throw error
    }
    try await repository.deletePlaylist(id)
    let remaining = try await repository.accountPlaylists()
    XCTAssertEqual(Set(remaining.map(\.id)), Set(baseline.map(\.id)))
  }

  func testSignedSimulatorCanPersistAndReadADeviceOnlyKeychainItem() throws {
    let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: "BitchPlay.KeychainValidation." + UUID().uuidString,
      kSecAttrAccount as String: "test"]
    defer { SecItemDelete(query as CFDictionary) }
    var entry = query
    entry[kSecValueData as String] = Data([1, 2, 3])
    entry[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
    XCTAssertEqual(SecItemAdd(entry as CFDictionary, nil), errSecSuccess)
    var read = query
    read[kSecReturnData as String] = true
    var result: CFTypeRef?
    XCTAssertEqual(SecItemCopyMatching(read as CFDictionary, &result), errSecSuccess)
    XCTAssertEqual(result as? Data, Data([1, 2, 3]))
  }

  @MainActor
  func testEmptyLocalStateNeverDeletesRemoteSongsOrPlaylists() async throws {
    let fixture = AccountPlaylistSyncFixture()
    let operations = await fixture.operations()
    let calls = AccountPlaylistCallLog()
    let song = Song(videoId: "keep", title: "Keep", artist: "Artist")
    let app = AppModel(stateURL: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString),
      scrobblePreferences: nil, accountLibraryRequest: { MusicLibrary(accountSongs: [song], favorites: []) },
      accountSongWrite: { id, saved in await calls.record(id + ":" + String(saved)) },
      accountPlaylistOperations: operations, automaticallySyncLocalLibrary: true,
      accountIdentifier: { "safety-account" }, sessionIsSignedIn: { true })
    app.musicLibrary.add(song)
    app.createPlaylist(named: "Keep remote playlist", songs: [song])
    await app.synchronizeAccountChanges()
    let playlist = try XCTUnwrap(app.playlists.first)
    try await Task.sleep(for: .milliseconds(5100))
    app.playlists = []
    app.musicLibrary = MusicLibrary()
    await app.synchronizeAccountChanges()
    let remote = try await operations.list()
    XCTAssertEqual(remote.count, 1)
    let writes = await calls.values
    XCTAssertTrue(writes.isEmpty)
    var emptyCopy = playlist
    emptyCopy.songs = []
    app.playlists = [emptyCopy]
    await app.synchronizeAccountChanges()
    let contents = try await operations.contents(try XCTUnwrap(playlist.accountPlaylistID))
    XCTAssertEqual(contents.map(\.id), [song.id])
    XCTAssertEqual(app.playlists.first?.songs.map(\.id), [song.id])
    app.invalidateAccountSession()
  }

  @MainActor
  func testLocalPlaylistSyncPreservesIdentityAndMirrorsBothDirections() async throws {
    let fixture = AccountPlaylistSyncFixture()
    let operations = await fixture.operations()
    let state = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: state) }
    let app = AppModel(stateURL: state, scrobblePreferences: nil,
      accountLibraryRequest: { MusicLibrary() }, accountPlaylistOperations: operations,
      automaticallySyncLocalLibrary: true, accountIdentifier: { "test-owner" }, sessionIsSignedIn: { true })
    let first = Song(videoId: "first", title: "First", artist: "Artist")
    let second = Song(videoId: "second", title: "Second", artist: "Artist")
    app.createPlaylist(named: "Repeated name", songs: [first, second])
    app.createPlaylist(named: "Repeated name", songs: [])
    await app.synchronizeLocalAccountPlaylists()
    XCTAssertEqual(app.playlists.count, 2)
    XCTAssertEqual(Set(app.playlists.compactMap(\.accountPlaylistID)).count, 2)
    let local = try XCTUnwrap(app.playlists.first)
    let remoteID = try XCTUnwrap(local.accountPlaylistID)
    await app.synchronizeLocalAccountPlaylists()
    let created = await fixture.creations
    XCTAssertEqual(created, 2)
    app.updatePlaylist(local.id, title: "Edited locally", songs: [second, first])
    await app.synchronizeLocalAccountPlaylists()
    let updated = try await operations.contents(remoteID)
    XCTAssertEqual(updated.map(\.id), [second.id, first.id])
    await fixture.externalEdit(remoteID, title: "Edited remotely", songs: [first])
    try await Task.sleep(for: .milliseconds(5100))
    await app.synchronizeLocalAccountPlaylists()
    XCTAssertEqual(app.playlists.first?.name, "Edited remotely")
    XCTAssertEqual(app.playlists.first?.songs.map(\.id), [first.id])
    let merged = LibraryPlaylistEntry.merged(library: MusicLibrary(), local: app.playlists,
      account: app.accountPlaylists, favorites: [])
    XCTAssertEqual(merged.count, 3)
    app.deletePlaylist(local.id)
    await app.synchronizeLocalAccountPlaylists()
    let remaining = try await operations.list()
    XCTAssertEqual(remaining.count, 1)
    XCTAssertFalse(remaining.contains { $0.id == remoteID })
    app.invalidateAccountSession()
  }

  @MainActor
  func testMixedPlaylistSyncNeverUploadsOrDropsLocalAudio() async throws {
    let fixture = AccountPlaylistSyncFixture()
    let operations = await fixture.operations()
    let state = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let app = AppModel(stateURL: state, scrobblePreferences: nil,
      accountLibraryRequest: { MusicLibrary() }, accountPlaylistOperations: operations,
      automaticallySyncLocalLibrary: true, accountIdentifier: { "test-owner" }, sessionIsSignedIn: { true })
    defer { app.invalidateAccountSession(); try? FileManager.default.removeItem(at: state) }
    let first = Song(videoId: "first", title: "First", artist: "Artist")
    let second = Song(videoId: "second", title: "Second", artist: "Artist")
    let third = Song(videoId: "third", title: "Third", artist: "Artist")
    let personal = Song(videoId: "local:personal", title: "Personal", artist: "Artist",
      localFile: "LocalMusic/Personal.m4a")
    app.createPlaylist(named: "Only local", songs: [personal])
    app.createPlaylist(named: "Mixed", songs: [first, personal, second])
    await app.synchronizeLocalAccountPlaylists()
    let playlists = try await operations.list()
    XCTAssertEqual(playlists.map(\.title), ["Mixed"])
    let id = try XCTUnwrap(playlists.first?.id)
    let initial = try await operations.contents(id)
    XCTAssertEqual(initial.map(\.id), [first.id, second.id])
    let localID = try XCTUnwrap(app.playlists.first { $0.name == "Mixed" }?.id)
    XCTAssertEqual(app.playlists.first { $0.id == localID }?.songs.map(\.id), [first.id, personal.id, second.id])

    app.updatePlaylist(localID, title: "Mixed", songs: [second, personal, first])
    await app.synchronizeLocalAccountPlaylists()
    let reordered = try await operations.contents(id)
    XCTAssertEqual(reordered.map(\.id), [second.id, first.id])

    await fixture.externalEdit(id, title: "Renamed", songs: [third, first])
    try await Task.sleep(for: .milliseconds(5100))
    await app.synchronizeLocalAccountPlaylists()
    let mirrored = try XCTUnwrap(app.playlists.first { $0.id == localID })
    XCTAssertEqual(mirrored.name, "Renamed")
    XCTAssertEqual(mirrored.songs.map(\.id), [third.id, personal.id, first.id])
  }

  @MainActor
  func testUncertainPlaylistCreationIsRecoveredWithoutCreatingADuplicate() async throws {
    let fixture = AccountPlaylistSyncFixture()
    await fixture.failFirstCreationResponse()
    let operations = await fixture.operations()
    let app = AppModel(stateURL: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString),
      scrobblePreferences: nil, accountLibraryRequest: { MusicLibrary() }, accountPlaylistOperations: operations,
      automaticallySyncLocalLibrary: true, accountIdentifier: { "test-owner" }, sessionIsSignedIn: { true })
    app.createPlaylist(named: "One playlist", songs: [Song(videoId: "track", title: "Track", artist: "Artist")])
    await app.synchronizeLocalAccountPlaylists()
    XCTAssertNotNil(app.accountPlaylistsError)
    await app.synchronizeLocalAccountPlaylists()
    XCTAssertNotNil(app.playlists.first?.accountPlaylistID)
    let created = await fixture.creations
    XCTAssertEqual(created, 1)
    app.invalidateAccountSession()
  }

  @MainActor
  func testAccountSongChangesSurviveFailureAndRespectRemoteRemoval() async throws {
    let state = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: state) }
    let fixture = AccountSongSyncFixture()
    let song = Song(videoId: "imported-recording", title: "Imported", artist: "Artist")
    let first = AppModel(stateURL: state, scrobblePreferences: nil,
      accountLibraryRequest: { await fixture.library() },
      accountSongWrite: { _, _ in throw URLError(.notConnectedToInternet) },
      accountRetryDelay: 0, automaticallySyncLocalLibrary: true, accountIdentifier: { "account-one" }, sessionIsSignedIn: { true })
    first.addToMusicLibrary(song)
    for _ in 0..<100 {
      if first.accountLibraryError != nil { break }
      try await Task.sleep(for: .milliseconds(10))
    }
    XCTAssertNotNil(first.accountLibraryError)
    for _ in 0..<100 {
      if let data = try? Data(contentsOf: state), String(decoding: data, as: UTF8.self).contains("imported-recording") { break }
      try await Task.sleep(for: .milliseconds(10))
    }
    let restored = AppModel(stateURL: state, scrobblePreferences: nil,
      accountLibraryRequest: { await fixture.library() },
      accountSongWrite: { id, saved in await fixture.write(id, saved: saved) },
      accountRetryDelay: 0, automaticallySyncLocalLibrary: true, accountIdentifier: { "account-one" }, sessionIsSignedIn: { true })
    await restored.refreshAccountLibrary()
    for _ in 0..<100 {
      if await fixture.writes.count == 1 { break }
      try await Task.sleep(for: .milliseconds(10))
    }
    await restored.refreshAccountLibrary()
    let writes = await fixture.writes
    XCTAssertEqual(writes, ["imported-recording:true"])
    XCTAssertTrue(restored.musicLibrary.songs.contains { $0.id == song.id })
    await fixture.write(song.id, saved: false)
    await restored.refreshAccountLibrary()
    XCTAssertFalse(restored.musicLibrary.songs.contains { $0.id == song.id })
    XCTAssertFalse(restored.accountLibrary.songs.contains { $0.id == song.id })
    restored.invalidateAccountSession()
    first.invalidateAccountSession()
  }

  @MainActor
  func testReceivedAccountSongsBecomePersistentLocalLibraryWithoutRemoteWrites() async throws {
    let writes = AccountPlaylistCallLog()
    let state = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: state) }
    let song = Song(videoId: "received-account-song", title: "Received", artist: "Artist", albumName: "Album")
    let incoming = MusicLibrary(accountSongs: [song], favorites: [])
    let app = AppModel(stateURL: state, scrobblePreferences: nil,
      accountLibraryRequest: { incoming }, accountSongWrite: { id, saved in
        await writes.record(id + ":" + String(saved))
      }, automaticallySyncLocalLibrary: true, accountIdentifier: { "incoming-account" }, sessionIsSignedIn: { true })
    XCTAssertTrue(app.musicLibrary.songs.isEmpty)
    await app.refreshAccountLibrary()
    XCTAssertEqual(app.musicLibrary.songs.map(\.id), [song.id])
    await app.refreshAccountLibrary()
    XCTAssertEqual(app.accountSyncPendingSongCount, 0)
    let outbound = await writes.values
    XCTAssertTrue(outbound.isEmpty)
    let offline = AppModel(stateURL: state, scrobblePreferences: nil, sessionIsSignedIn: { false })
    XCTAssertEqual(offline.musicLibrary.songs.map(\.song), [song])
    app.invalidateAccountSession()
    offline.invalidateAccountSession()
  }

  @MainActor
  func testReceivedAccountSongRemovalUpdatesLocalMirrorWithoutReaddingIt() async throws {
    let state = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: state) }
    let fixture = AccountSongSyncFixture()
    await fixture.write("received-song", saved: true)
    let app = AppModel(stateURL: state, scrobblePreferences: nil,
      accountLibraryRequest: { await fixture.library() },
      accountSongWrite: { id, saved in await fixture.write(id, saved: saved) },
      automaticallySyncLocalLibrary: true, accountIdentifier: { "incoming-account" }, sessionIsSignedIn: { true })
    await app.refreshAccountLibrary()
    XCTAssertEqual(app.musicLibrary.songs.map(\.id), ["received-song"])
    await fixture.write("received-song", saved: false)
    await app.refreshAccountLibrary()
    await app.refreshAccountLibrary()
    XCTAssertTrue(app.musicLibrary.songs.isEmpty)
    XCTAssertEqual(app.accountSyncPendingSongCount, 0)
    let writes = await fixture.writes
    XCTAssertEqual(writes, ["received-song:true", "received-song:false"])
    app.invalidateAccountSession()
  }

  @MainActor
  func testAccountLibraryRefreshSharesAnInFlightRequest() async throws {
    let calls = AccountPlaylistCallLog()
    let app = AppModel(stateURL: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString),
      scrobblePreferences: nil, accountLibraryRequest: {
        await calls.record("read")
        try await Task.sleep(for: .milliseconds(100))
        return MusicLibrary(accountSongs: [Song(videoId: "saved", title: "Saved", artist: "Artist")], favorites: [])
      }, sessionIsSignedIn: { true })
    async let first: Void = app.refreshAccountLibrary()
    async let second: Void = app.refreshAccountLibrary()
    _ = await (first, second)
    let events = await calls.values
    XCTAssertEqual(events, ["read"])
    XCTAssertEqual(app.accountLibrary.songs.map(\.id), ["saved"])
  }

  @MainActor
  func testAccountSyncRefreshesWhileActiveAndStopsInBackground() async throws {
    let calls = AccountPlaylistCallLog()
    let operations = AccountPlaylistOperations(list: { [] }, create: { _, _ in "" },
      add: { _, _ in }, ownership: { _ in false }, rename: { _, _ in }, delete: { _ in })
    let app = AppModel(stateURL: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString),
      scrobblePreferences: nil, accountLibraryRequest: {
        await calls.record("read")
        let events = await calls.values
        return MusicLibrary(accountSongs: events.count == 1
          ? [Song(videoId: "remote", title: "Remote", artist: "Artist")] : [], favorites: [])
      }, accountPlaylistOperations: operations, accountSyncInterval: .milliseconds(50), sessionIsSignedIn: { true })
    app.setAccountSyncActive(true)
    app.setAccountSyncActive(true)
    for _ in 0..<30 {
      if await calls.values.count >= 2 { break }
      try await Task.sleep(for: .milliseconds(20))
    }
    app.setAccountSyncActive(false)
    let stopped = await calls.values.count
    XCTAssertGreaterThanOrEqual(stopped, 2)
    XCTAssertTrue(app.accountLibrary.songs.isEmpty)
    try await Task.sleep(for: .milliseconds(150))
    let after = await calls.values.count
    XCTAssertEqual(after, stopped)
    app.setAccountSyncActive(true)
    for _ in 0..<30 {
      if await calls.values.count > stopped { break }
      try await Task.sleep(for: .milliseconds(20))
    }
    app.setAccountSyncActive(false)
    let resumed = await calls.values.count
    XCTAssertGreaterThan(resumed, stopped)
  }

  @MainActor
  func testRapidAccountSongChangesShareOneLibraryReload() async throws {
    let calls = AccountPlaylistCallLog()
    let refreshed = expectation(description: "library refreshed after writes")
    let app = AppModel(stateURL: URL(fileURLWithPath: "/tmp/account-batch-" + UUID().uuidString),
      scrobblePreferences: nil, accountLibraryRequest: {
        await calls.record("reload")
        refreshed.fulfill()
        return MusicLibrary()
      }, accountSongWrite: { id, saved in
        await calls.record(id + ":" + String(saved))
      }, sessionIsSignedIn: { true })
    for id in ["one", "two", "three", "four"] {
      app.syncAccountSong(Song(videoId: id, title: id, artist: "Artist"), saved: true)
    }
    await fulfillment(of: [refreshed], timeout: 3)
    let events = await calls.values
    XCTAssertEqual(events.filter { $0 == "reload" }.count, 1)
    XCTAssertEqual(Set(events.filter { $0 != "reload" }), ["one:true", "two:true", "three:true", "four:true"])
    XCTAssertEqual(events.last, "reload")
  }

  func testAccountLibraryWritesUseOnlyTheRequestedSongsLibraryAction() async throws {
    for defaultIcon in ["LIBRARY_ADD", "LIBRARY_REMOVE", "BOOKMARK_BORDER", "BOOKMARK"] {
      let calls = CatalogueRequestProbe()
      let payload: [String: Any] = ["playlistPanelVideoRenderer": [
        "videoId": "exact-song", "menu": ["items": [
          ["toggleMenuServiceItemRenderer": ["defaultIcon": ["iconType": "HISTORY"],
            "defaultServiceEndpoint": ["feedbackEndpoint": ["feedbackToken": "wrong-history-action"]]]],
          ["toggleMenuServiceItemRenderer": ["defaultIcon": ["iconType": defaultIcon],
            "toggledIcon": ["iconType": "LIBRARY_SAVED"],
            "defaultServiceEndpoint": ["feedbackEndpoint": ["feedbackToken": "library-action"]]]]
        ]]]]
      let next = try JSONSerialization.data(withJSONObject: payload)
      let client = InnertubeClient(requestData: { request in
        await calls.record(request)
        let data = request.url!.lastPathComponent == "next" ? next
          : Data("{\"feedbackResponses\":[{\"isProcessed\":true}]}".utf8)
        return (data, HTTPURLResponse(url: request.url!, statusCode: 200,
          httpVersion: nil, headerFields: nil)!)
      }, sessionCookie: { "SAPISID=fixture-session" })
      try await MusicRepository(api: client).setAccountLibrarySong("exact-song", saved: true)
      let requests = await calls.requests
      XCTAssertEqual(requests.count, ["LIBRARY_ADD", "BOOKMARK_BORDER"].contains(defaultIcon) ? 2 : 1)
      if ["LIBRARY_ADD", "BOOKMARK_BORDER"].contains(defaultIcon) {
        let body = try JSONSerialization.jsonObject(with: XCTUnwrap(requests.last?.httpBody)) as? [String: Any]
        XCTAssertEqual(body?["feedbackTokens"] as? [String], ["library-action"])
      }
    }
  }

  func testAccountVerificationRejectsSuccessfulGuestResponses() async throws {
    for response in ["{}", "{\"error\":{\"message\":\"Sign in\"}}",
      "{\"activeAccountHeaderRenderer\":{\"accountName\":{\"simpleText\":\" \"}}}"] {
      let client = InnertubeClient(requestData: { request in
        (Data(response.utf8), HTTPURLResponse(url: request.url!, statusCode: 200,
          httpVersion: nil, headerFields: nil)!)
      }, sessionCookie: { "SAPISID=test-session" })
      do {
        _ = try await MusicRepository(api: client).account()
        XCTFail("A guest response must not validate a connected account")
      } catch {}
    }
    let response = "{\"activeAccountHeaderRenderer\":{\"accountName\":{\"simpleText\":\"Confirmed account\"}}}"
    let client = InnertubeClient(requestData: { request in
      (Data(response.utf8), HTTPURLResponse(url: request.url!, statusCode: 200,
        httpVersion: nil, headerFields: nil)!)
    }, sessionCookie: { "SAPISID=test-session" })
    let account = try await MusicRepository(api: client).account()
    XCTAssertEqual(account.name, "Confirmed account")
  }

  func testTypeaheadUsesAccountSuggestionsAndOnlyFallsBackToPublicSearchWhenNeeded() async throws {
    let calls = CatalogueRequestProbe()
    let row: [String: Any] = ["musicResponsiveListItemRenderer": [
      "playlistItemData": ["videoId": "personalized"],
      "flexColumns": [["musicResponsiveListItemFlexColumnRenderer": [
        "text": ["runs": [["text": "Personalized"]]],
      ]]],
    ]]
    let recommended = try JSONSerialization.data(withJSONObject: ["items": [["query": "recommended"], row]])
    let completionsOnly = try JSONSerialization.data(withJSONObject: ["items": [["query": "fallback query"]]])
    let publicResults = try JSONSerialization.data(withJSONObject: ["items": [row]])
    let client = InnertubeClient(requestData: { request in
      await calls.record(request)
      let body = JSON(try JSONSerialization.jsonObject(with: request.httpBody ?? Data()))
      let response = switch body["input"]?.string {
      case "recommend": recommended
      case "fallback": completionsOnly
      default: publicResults
      }
      return (response, HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
    }, sessionCookie: { "SAPISID=fixture" })
    let repo = MusicRepository(api: client)
    let personalized = await repo.typeahead("recommend")
    XCTAssertEqual(personalized.0, ["recommended"])
    XCTAssertEqual(personalized.1.map(\.id), ["song:personalized"])
    let fallback = await repo.typeahead("fallback")
    XCTAssertEqual(fallback.0, ["fallback query"])
    XCTAssertEqual(fallback.1.map(\.id), ["song:personalized"])
    let requests = await calls.requests
    XCTAssertEqual(requests.map { $0.url?.lastPathComponent }, ["get_search_suggestions", "get_search_suggestions", "search"])
    XCTAssertNotNil(requests.first?.value(forHTTPHeaderField: "Authorization"))
    XCTAssertNil(requests.last?.value(forHTTPHeaderField: "Cookie"))
    XCTAssertNil(requests.last?.value(forHTTPHeaderField: "Authorization"))
  }

  func testAccountLibraryRejectsAnExpiredSessionBeforePublishingAnyPage() async throws {
    let guest = InnertubeClient(requestData: { _ in
      XCTFail("An account-only request must wait for a signed session")
      throw URLError(.userAuthenticationRequired)
    })
    do {
      _ = try await MusicRepository(api: guest).accountPlaylists()
      XCTFail("Playlist reads require a connected account")
    } catch let error as NetworkError {
      XCTAssertEqual(error, .accountSessionExpired)
    }

    let client = InnertubeClient(requestData: { request in
      let continuing = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)?
        .queryItems?.contains { $0.name == "ctoken" } == true
      let json = continuing
        ? #"{"responseContext":{"mainAppWebResponseContext":{"loggedOut":true}}}"#
        : #"{"continuationCommand":{"token":"next-page"},"responseContext":{"mainAppWebResponseContext":{"loggedOut":false}}}"#
      return (Data(json.utf8), HTTPURLResponse(url: request.url!, statusCode: 200,
        httpVersion: nil, headerFields: nil)!)
    }, sessionCookie: { "SAPISID=test-session" })
    do {
      _ = try await MusicRepository(api: client).accountPlaylists()
      XCTFail("A guest continuation cannot complete a signed-in snapshot")
    } catch let error as NetworkError {
      XCTAssertEqual(error, .accountSessionExpired)
    }
  }

  func testFullStorageIsDistinctFromHTTPRefusalAndCancellation() {
    let posix = NSError(domain: NSPOSIXErrorDomain, code: Int(ENOSPC))
    let wrapped = NSError(domain: NSCocoaErrorDomain, code: CocoaError.fileWriteUnknown.rawValue,
      userInfo: [NSUnderlyingErrorKey: posix])
    XCTAssertTrue(NetworkAudioDownloader.isStorageFull(wrapped))
    XCTAssertTrue(NetworkAudioDownloader.isStorageFull(CocoaError(.fileWriteOutOfSpace)))
    XCTAssertFalse(NetworkAudioDownloader.isStorageFull(NetworkError.download(403, 1_048_576)))
    XCTAssertFalse(NetworkAudioDownloader.isStorageFull(CancellationError()))
  }

  func testAndroidRangesConsumesAndValidatesPreparedFirstResponse() async throws {
    let url = try XCTUnwrap(URL(string: "https://first.example/audio"))
    for firstRange in ["bytes 0-1/4", "bytes 2-3/4"] {
      let firstResponse = try XCTUnwrap(HTTPURLResponse(url: url, statusCode: 206,
        httpVersion: nil, headerFields: ["Content-Range": firstRange]))
      var stream = ResolvedStream(url: url, headers: [:], bitrate: 128000, mime: "audio/mp4",
        contentLength: 4, rangeChunkSize: 2)
      stream.initialRange = .success((Data([1, 2]), firstResponse))
      do {
        let output = try await NetworkAudioDownloader.downloadAndroidRanges(
          stream, videoId: "recording", progress: nil, send: { request in
            XCTAssertEqual(request.value(forHTTPHeaderField: "Range"), "bytes=2-3")
            return (Data([3, 4]), try XCTUnwrap(HTTPURLResponse(url: url, statusCode: 206,
              httpVersion: nil, headerFields: ["Content-Range": "bytes 2-3/4"])))
          })
        defer { try? FileManager.default.removeItem(at: output) }
        XCTAssertEqual(firstRange, "bytes 0-1/4")
        XCTAssertEqual(try Data(contentsOf: output), Data([1, 2, 3, 4]))
      } catch let error as NetworkError {
        XCTAssertEqual(firstRange, "bytes 2-3/4")
        XCTAssertEqual(error, .download(206, 0))
      }
    }
  }

  func testAndroidRangesResumeWithReplacementProfileLimit() async throws {
    let first = try XCTUnwrap(URL(string: "https://first.example/audio"))
    let second = try XCTUnwrap(URL(string: "https://second.example/audio"))
    let initial = ResolvedStream(url: first, headers: [:], bitrate: 128000, mime: "audio/mp4",
      contentLength: 4, profileID: "web", formatID: 140, rangeChunkSize: 2)
    let replacement = ResolvedStream(url: second, headers: [:], bitrate: 128000, mime: "audio/mp4",
      contentLength: 4, profileID: "tv", formatID: 140, rangeChunkSize: 1)
    let probe = DownloadRecordingProbe()
    let output = try await NetworkAudioDownloader.downloadAndroidRanges(
      initial, videoId: "recording", progress: nil, firstChunk: { data in
        XCTAssertEqual(data, Data([1, 2]))
        await probe.record("preview")
      }, send: { request in
        let url = try XCTUnwrap(request.url)
        let range = try XCTUnwrap(request.value(forHTTPHeaderField: "Range"))
        await probe.record(url == first ? "first:" + range : "second:" + range)
        let chunk: (Data, Int, String?)
        switch (url == first, range) {
        case (true, "bytes=0-1"): chunk = (Data([1, 2]), 206, "bytes 0-1/4")
        case (true, "bytes=2-3"): chunk = (Data(), 403, nil)
        case (false, "bytes=2-2"): chunk = (Data([3]), 206, "bytes 2-2/4")
        case (false, "bytes=3-3"): chunk = (Data([4]), 206, "bytes 3-3/4")
        default: throw URLError(.badServerResponse)
        }
        let headers = chunk.2.map { ["Content-Range": $0] }
        return (chunk.0, try XCTUnwrap(HTTPURLResponse(url: url, statusCode: chunk.1,
          httpVersion: nil, headerFields: headers)))
      }, reportRefusal: { stream, id in
        await probe.record("refused:" + (stream.profileID ?? "") + ":" + id)
      }, resolve: { _ in replacement })
    defer { try? FileManager.default.removeItem(at: output) }
    XCTAssertEqual(try Data(contentsOf: output), Data([1, 2, 3, 4]))
    let events = await probe.events
    XCTAssertEqual(events, ["first:bytes=0-1", "preview", "first:bytes=2-3", "refused:web:recording",
      "second:bytes=2-2", "second:bytes=3-3"])
  }

  func testAndroidRangesRejectMismatchedBytesAndPreserveRefusalOffset() async throws {
    let url = try XCTUnwrap(URL(string: "https://example.com/audio"))
    let stream = ResolvedStream(url: url, headers: [:], bitrate: 128000, mime: "audio/mp4",
      contentLength: 4, formatID: 140, rangeChunkSize: 2)
    for status in [200, 206, 403] {
      do {
        let output = try await NetworkAudioDownloader.downloadAndroidRanges(
          stream, videoId: "recording", progress: nil, send: { request in
            let first = request.value(forHTTPHeaderField: "Range") == "bytes=0-1"
            let response = try XCTUnwrap(HTTPURLResponse(url: url, statusCode: first ? 206 : status,
              httpVersion: nil, headerFields: ["Content-Range": "bytes 0-1/4"]))
            return (Data([1, 2]), response)
          }, reportRefusal: { _, _ in }, resolve: { _ in throw NetworkError.noAudio })
        try? FileManager.default.removeItem(at: output)
        XCTFail("Invalid response at byte 2 completed the file")
      } catch {
        XCTAssertEqual(error as? NetworkError, .download(status, 2))
      }
    }
  }

  func testDownloadUsesValidatedAudioIdentityForDirectAndFallbackTransfers() async throws {
    let original = Song(videoId: "clip", title: "Title", artist: "Artist", musicVideoType: "MUSIC_VIDEO_TYPE_OMV")
    let selected = Song(videoId: "official-audio", title: "Title", artist: "Artist", isExplicit: true,
      musicVideoType: "MUSIC_VIDEO_TYPE_ATV")
    let output = URL(fileURLWithPath: "/tmp/validated-audio.m4a")
    for refused in [false, true] {
      let probe = DownloadRecordingProbe()
      let result = try await NetworkAudioDownloader.downloadRecording(original, progress: { _ in },
        preferredSong: { _ in selected }, resolve: { id in
          await probe.record("resolve:" + id)
          if refused { throw URLError(.cannotConnectToHost) }
          return ResolvedStream(url: output, headers: [:], bitrate: 128000, mime: "audio/mp4", contentLength: 1)
        }, transfer: { _, id, _ in await probe.record("transfer:" + id); return output },
        fallback: { id in await probe.record("fallback:" + id); return output })
      XCTAssertEqual(result, output)
      let events = await probe.events
      XCTAssertEqual(events, ["resolve:official-audio", (refused ? "fallback:" : "transfer:") + "official-audio"])
    }
  }

  func testRejectedDownloadEditionNeverOpensTheOriginalClipAndFailedTransferIsNotRepeated() async throws {
    let song = Song(videoId: "clip", title: "Title", artist: "Artist", musicVideoType: "MUSIC_VIDEO_TYPE_OMV")
    let probe = DownloadRecordingProbe(), output = URL(fileURLWithPath: "/tmp/unused-audio.m4a")
    for refusedEdition in [true, false] {
      do {
        _ = try await NetworkAudioDownloader.downloadRecording(song, progress: { _ in },
          preferredSong: { value in if refusedEdition { throw NetworkError.noAudio }; return value },
          resolve: { _ in
            await probe.record("resolve")
            return ResolvedStream(url: output, headers: [:], bitrate: 128000, mime: "audio/mp4", contentLength: 1)
          }, transfer: { _, _, _ in await probe.record("transfer-failed"); throw NetworkError.noAudio },
          fallback: { _ in await probe.record("unexpected-fallback"); return output })
        XCTFail("Refused edition or exhausted transfer must fail")
      } catch {}
      let events = await probe.events
      XCTAssertEqual(events, refusedEdition ? [] : ["resolve", "transfer-failed"])
    }
  }
  @MainActor func testAudioCacheLookupFindsEveryStoredFormatWithoutScanningUnrelatedFiles() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let cache = AudioCacheStore(root: root)
    for index in 0..<2_000 {
      try Data().write(to: root.appendingPathComponent("unrelated-\(index).m4a"))
    }
    for ext in ["m4a", "mp3", "flac", "wav", "aac", "aif", "aiff", "caf", "webm", "opus", "ogg", "audio"] {
      let expected = root.appendingPathComponent("recording-\(ext).\(ext)")
      try Data([1]).write(to: expected)
      XCTAssertEqual(cache.file(for: "recording-\(ext)"), expected)
    }
    let begin = ContinuousClock.now
    for _ in 0..<100 { XCTAssertNil(cache.file(for: "missing-recording")) }
    print("CACHE_LOOKUP unrelated=2000 lookups=100 elapsed=\(begin.duration(to: .now))")
    XCTAssertNil(cache.file(for: "recording"))
    try cache.clear()
    XCTAssertNil(cache.file(for: "recording-m4a"))
  }
  func testOfflineLyricsKeepEveryFoundSourceAndExactWordSyllableAndBackingVocalTiming() async throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let store = OfflineLyricsStore(root: folder)
    let repository = LyricsRepository(offline: store)
    let song = Song(videoId: "offline-lyrics-audit", title: "Held words", artist: "Artist", albumName: "Album")
    let probe = OfflineLyricsProbe()
    try await repository.downloadAllSources(for: song) { source in await probe.rows(source) }
    let requests = await probe.snapshot()
    XCTAssertEqual(Set(requests.requested), Set(LyricsSource.allCases))
    XCTAssertLessThanOrEqual(requests.peak, 2)
    let restored = OfflineLyricsStore(root: folder)
    let saved = await restored.load(song)
    XCTAssertEqual(saved.count, 3)
    let word = try XCTUnwrap(saved[.better]?.first?.words.first)
    XCTAssertEqual(word.start, 1.25); XCTAssertEqual(word.end, 3.75)
    XCTAssertEqual(word.syllables.first?.startCharacter, 0)
    XCTAssertEqual(word.syllables.first?.endCharacter, 2)
    XCTAssertEqual(saved[.better]?.first?.background?.text, "(Oh)")
    XCTAssertEqual(saved[.better]?.first?.background?.words.first?.start, 2.1)
    XCTAssertEqual(saved[.better]?.first?.alignedEnd, true)
    XCTAssertEqual(saved[.better]?.first?.sungUntil, 4.0)
    let offlineRepository = LyricsRepository(offline: restored)
    for source in saved.keys {
      let rows = try await offlineRepository.lyrics(for: song, sources: [source])
      XCTAssertEqual(rows.first { !$0.text.isEmpty }?.text, "Oh")
      XCTAssertEqual(rows.first { !$0.text.isEmpty }?.source, source.label)
    }
    var other = song; other.title = "Different recording"
    let unrelated = await restored.load(other)
    XCTAssertTrue(unrelated.isEmpty)
    let bytes = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.fileSizeKey])
      .reduce(0) { $0 + ((try? $1.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) }
    print("OFFLINE_LYRICS fixture_sources=\(saved.count) bytes=\(bytes)")
    XCTAssertLessThan(bytes, 10_000)
  }

  func testOfflineLyricsCollectionLimitsConcurrentSongsAndKeepsPartialResultsOnCancellation() async throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let store = OfflineLyricsStore(root: folder), probe = OfflineLyricsProbe()
    try await withThrowingTaskGroup(of: Void.self) { group in
      for index in 0..<5 {
        let song = Song(videoId: "offline-\(index)", title: "Song \(index)", artist: "Artist")
        group.addTask { try await store.download(song) { source in await probe.rows(source) } }
      }
      try await group.waitForAll()
    }
    let snapshot = await probe.snapshot()
    XCTAssertEqual(snapshot.requested.count, 5 * LyricsSource.allCases.count)
    XCTAssertLessThanOrEqual(snapshot.peak, 4)
    let song = Song(videoId: "cancelled", title: "Cancelled", artist: "Artist")
    let worker = Task { try await store.download(song) { source in
      if source == .bini { return [LyricLine(time: 0, text: "Saved before cancellation")] }
      try? await Task.sleep(for: .seconds(1)); return []
    } }
    try await Task.sleep(for: .milliseconds(100)); worker.cancel()
    do { try await worker.value; XCTFail("Cancelled lyrics fetch must stop") } catch is CancellationError {}
    let partial = await store.load(song)
    XCTAssertEqual(partial[.bini]?.first?.text, "Saved before cancellation")
  }

  @MainActor func testAudioDownloadCollectsLyricsBeforeCompletingAndPreservesAudioIfLyricsFail() async throws {
    let state = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let probe = OfflineLyricsProbe()
    let app = AppModel(stateURL: state, scrobblePreferences: nil, networkMetered: { false },
      cacheArtwork: { _ in nil }, downloadLyrics: { song in
        await probe.recordDownload(song.id)
        throw URLError(.notConnectedToInternet)
      }, downloadAudio: { _, _ in
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".m4a")
        try Data([1, 2, 3]).write(to: file); return file
      }, sessionIsSignedIn: { false })
    defer { for record in app.downloads { app.removeDownload(record) }; try? FileManager.default.removeItem(at: state) }
    let song = Song(videoId: "download-with-lyrics", title: "Download", artist: "Artist")
    app.download(song)
    for _ in 0..<100 where app.downloadStates[song.id] != .complete {
      try await Task.sleep(for: .milliseconds(10))
    }
    XCTAssertEqual(app.downloadStates[song.id], .complete)
    XCTAssertEqual(app.downloads.count, 1)
    let downloads = await probe.downloads
    XCTAssertEqual(downloads, [song.id])
  }

  @MainActor func testExistingAudioBackfillsLyricsWithoutRequestingItsAudioAgain() async throws {
    let state = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let probe = OfflineLyricsProbe()
    let app = AppModel(stateURL: state, scrobblePreferences: nil, networkMetered: { false },
      cacheArtwork: { _ in nil }, downloadLyrics: { await probe.recordDownload($0.id) },
      downloadAudio: { _, _ in XCTFail("Audio already exists"); throw URLError(.notConnectedToInternet) },
      sessionIsSignedIn: { false })
    let song = Song(videoId: "legacy-downloaded-lyrics", title: "Saved", artist: "Artist")
    let name = UUID().uuidString + ".m4a"
    let record = DownloadRecord(song: song, fileName: name, downloadedAt: .now)
    try FileManager.default.createDirectory(at: record.fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data([1, 2, 3]).write(to: record.fileURL)
    app.downloads = [record]
    defer { for record in app.downloads { app.removeDownload(record) }; try? FileManager.default.removeItem(at: state) }
    XCTAssertTrue(app.download(song))
    for _ in 0..<100 where app.downloadStates[song.id] != .complete {
      try await Task.sleep(for: .milliseconds(10))
    }
    XCTAssertEqual(app.downloads.first?.fileURL, record.fileURL)
    XCTAssertEqual(app.downloads.first?.offlineLyricsComplete, true)
    let requested = await probe.downloads
    XCTAssertEqual(requested, [song.id])
    XCTAssertFalse(app.download(song))
  }
  func testOriginalVideoAudioRemainsPlayableWhenNoAudioReleaseExistsInAnyCollection() async throws {
    for refusedSearch in [false, true] {
      let client = InnertubeClient(requestData: { request in
        if refusedSearch { throw URLError(.notConnectedToInternet) }
        return (Data("{}".utf8), HTTPURLResponse(url: request.url!, statusCode: 200,
          httpVersion: "HTTP/1.1", headerFields: nil)!)
      }, sessionCookie: { nil })
      let repository = MusicRepository(api: client)
      var video = Song(videoId: "chart-video", title: "Video-only recording", artist: "Artist",
        durationText: "3:30", musicVideoType: "MUSIC_VIDEO_TYPE_OMV", allowsOriginalVideoPlayback: true)
      let selected = try await repository.preferredPlaybackSong(video)
      XCTAssertEqual(selected.id, video.id)
      video.allowsOriginalVideoPlayback = nil
      video.albumBrowseId = "MPREalbum"
      let albumSelection = try await repository.preferredPlaybackSong(video)
      XCTAssertEqual(albumSelection.id, video.id)
      XCTAssertEqual(albumSelection.albumBrowseId, video.albumBrowseId)
    }
  }

  func testAlbumUsesItsOfficialAudioPlaylistAndKeepsItsOwnHeader() async throws {
    let albumID = "MPREb_n6O0B5kdzXZ"
    let playlistID = "VLOLAK5uy_kGYO_BlJAEfGNn-amRdE_ZQtCevn50xi8"
    let cover = URL(string: "https://example.com/trinity.jpg")!
    func row(_ id: String, _ title: String, _ type: String) -> [String: Any] {
      ["musicResponsiveListItemRenderer": [
        "title": ["runs": [["text": title]]],
        "subtitle": ["runs": [["text": "Laylow"]]],
        "playlistItemData": ["videoId": id],
        "navigationEndpoint": ["watchEndpoint": [
          "videoId": id, "watchEndpointMusicSupportedConfigs": ["watchEndpointMusicConfig": ["musicVideoType": type]]
        ]]
      ]]
    }
    let studio = "MUSIC_VIDEO_TYPE_ATV", clip = "MUSIC_VIDEO_TYPE_OMV"
    let initialisation = row("7-q_u7gLU1s", "Initialisation", studio)
    let album = try JSONSerialization.data(withJSONObject: [
      "musicResponsiveHeaderRenderer": [
        "title": ["runs": [["text": "TRINITY"]]],
        "thumbnail": ["thumbnails": [["url": cover.absoluteString]]],
        "buttons": [["musicPlayButtonRenderer": ["playNavigationEndpoint": [
          "watchPlaylistEndpoint": ["playlistId": String(playlistID.dropFirst(2))]
        ]]]]
      ],
      "musicPlaylistShelfRenderer": ["contents": [
        initialisation, row("y6XWegR-HYE", "MEGATRON", clip),
        row("Ta-3VizBGtQ", "TRINITYVILLE", clip)
      ]]
    ])
    let playlist = try JSONSerialization.data(withJSONObject: [
      "musicPlaylistShelfRenderer": ["contents": [
        initialisation, row("h1h-4la5Xrk", "MEGATRON", studio),
        row("JQATkTzD43Y", "TRINITYVILLE", studio)
      ]]
    ])
    for usable in [true, false] {
      let requests = CatalogueRequestProbe()
      let client = InnertubeClient(requestData: { request in
        await requests.record(request)
        let body = try JSONSerialization.jsonObject(with: request.httpBody ?? Data()) as? [String: Any]
        let id = body?["browseId"] as? String
        let data = id == albumID ? album : usable ? playlist : Data("{}".utf8)
        return (data, HTTPURLResponse(url: request.url!, statusCode: 200,
          httpVersion: "HTTP/1.1", headerFields: nil)!)
      }, sessionCookie: { nil })
      let result = try await MusicRepository(api: client).detail(albumID)
      XCTAssertEqual(result.title, "TRINITY")
      XCTAssertEqual(result.kind, .album)
      XCTAssertEqual(result.thumbnailURL, cover)
      XCTAssertEqual(result.songs.map(\.id), usable
        ? ["7-q_u7gLU1s", "h1h-4la5Xrk", "JQATkTzD43Y"]
        : ["7-q_u7gLU1s", "y6XWegR-HYE", "Ta-3VizBGtQ"])
      XCTAssertTrue(result.songs.allSatisfy {
        $0.albumBrowseId == albumID && $0.allowsOriginalVideoPlayback != true
      })
      if usable { XCTAssertTrue(result.songs.allSatisfy(\.isOfficialAudio)) }
      let sent = await requests.requests
      XCTAssertEqual(sent.count, 2)
      let last = try JSONSerialization.jsonObject(with: try XCTUnwrap(sent.last?.httpBody)) as? [String: Any]
      XCTAssertEqual(last?["browseId"] as? String, playlistID)
    }
  }

  func testSharedBitChordPoTokenCodecPreservesPlainAndScrambledChallengeFields() throws {
    let challenge: [Any] = ["message", [NSNull(), "globalThis.testInterpreter = true;"],
      [NSNull(), "https://www.youtube.com/interpreter"], "hash", "program", "testVM", NSNull(), "experiments"]
    let bytes = try JSONSerialization.data(withJSONObject: challenge)
    let scrambled = Data(bytes.map { UInt8(truncatingIfNeeded: Int($0) - 97) }).base64EncodedString()
      .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: ".")
    let wire = NativePoTokenWire()
    let plain = try JSONSerialization.data(withJSONObject: [challenge])
    let encoded = try JSONSerialization.data(withJSONObject: [NSNull(), scrambled])
    for raw in [plain, encoded] {
      let json = try XCTUnwrap(wire.challenge(raw: String(decoding: raw, as: UTF8.self)))
      let parsed = JSON(try JSONSerialization.jsonObject(with: Data(json.utf8)))
      XCTAssertEqual(parsed["messageId"]?.string, "message")
      XCTAssertEqual(parsed["program"]?.string, "program")
      XCTAssertEqual(parsed["globalName"]?.string, "testVM")
      XCTAssertEqual(parsed["clientExperimentsStateBlob"]?.string, "experiments")
      XCTAssertEqual(parsed["interpreterJavascript"]?["privateDoNotAccessOrElseSafeScriptWrappedValue"]?.string,
        "globalThis.testInterpreter = true;")
    }
    XCTAssertNil(wire.challenge(raw: "[]"))
    XCTAssertNil(wire.challenge(raw: "not json"))
    XCTAssertTrue(wire.page().contains("async function createPoTokenMinter"))
    XCTAssertEqual(wire.identifier(value: "é𐐀"), "new Uint8Array([195,169,240,144,144,128])")
  }
  func testSharedBitChordPoTokenIntegrityCodecUsesTheOriginalByteValuesAndLifetime() throws {
    let wire = NativePoTokenWire()
    let integrity = try XCTUnwrap(wire.integrity(raw: #"["AAF/gP8=",3600]"#))
    XCTAssertEqual(integrity.script, "new Uint8Array([0,1,127,128,255])")
    XCTAssertEqual(integrity.lifetimeSeconds, 3600)
    XCTAssertNil(wire.integrity(raw: #"["not-base64!",3600]"#))
  }

  func testAudioEditionUsesExactSearchMetadataWithoutBlockingOnTheRadioEndpoint() async throws {
    func row(_ id: String, explicit: Bool, artist: String = "Artist", title: String = "Known Song") -> [String: Any] {
      var row: [String: Any] = [
        "title": ["runs": [["text": title]]],
        "subtitle": ["runs": [["text": artist], ["text": " • "], ["text": "3:30"]]],
        "navigationEndpoint": ["watchEndpoint": ["videoId": id,
          "watchEndpointMusicSupportedConfigs": ["watchEndpointMusicConfig": ["musicVideoType": "MUSIC_VIDEO_TYPE_ATV"]]]]]
      if explicit { row["badges"] = [["icon": ["iconType": "MUSIC_EXPLICIT_BADGE"]]] }
      return ["musicTwoRowItemRenderer": row]
    }
    let data = try JSONSerialization.data(withJSONObject: ["contents": [row("selected", explicit: false),
      row("explicit", explicit: true), row("wrong-artist", explicit: true, artist: "Cover Artist"),
      row("remix", explicit: true, title: "Known Song (Remix)")]])
    let requests = CatalogueRequestProbe()
    let client = InnertubeClient(requestData: { request in
      await requests.record(request)
      guard request.url?.lastPathComponent == "search" else { throw URLError(.timedOut) }
      return (data, HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: nil)!)
    }, sessionCookie: { nil })
    let repository = MusicRepository(api: client)
    let chosen = Song(videoId: "selected", title: "Known Song", artist: "Artist", allowsOriginalVideoPlayback: true)
    let preferred = try await repository.preferredPlaybackSong(chosen)
    XCTAssertEqual(preferred.id, "explicit")
    XCTAssertEqual(preferred.durationText, "3:30")
    XCTAssertTrue(preferred.isOfficialAudio)
    XCTAssertEqual(preferred.isExplicit, true)
    let sent = await requests.requests
    XCTAssertEqual(sent.map { $0.url?.lastPathComponent }, ["search"],
      "The existing metadata must avoid a second next/radio request without weakening version matching")
    let cached = try await repository.preferredPlaybackSong(chosen)
    XCTAssertEqual(cached.id, "explicit")
    let repeated = await requests.requests
    XCTAssertEqual(repeated.count, 1)
  }

  func testPublicSearchAndItsContinuationNeverAttachAStoredAccountSession() async throws {
    let requests = CatalogueRequestProbe()
    let client = InnertubeClient(requestData: { request in
      await requests.record(request)
      return (Data("{}".utf8), HTTPURLResponse(url: request.url!, statusCode: 200,
        httpVersion: "HTTP/1.1", headerFields: nil)!)
    }, sessionCookie: { "SAPISID=fixture-expired-session" }, languageTag: { "fr-FR" })
    _ = try await client.search("Laylow", filter: .songs)
    _ = try await client.searchContinuation("continuation-fixture")
    _ = try await client.browse("FEmusic_home")
    let sent = await requests.requests
    XCTAssertEqual(sent.count, 3)
    for request in sent.prefix(2) {
      XCTAssertNil(request.value(forHTTPHeaderField: "Cookie"))
      XCTAssertNil(request.value(forHTTPHeaderField: "Authorization"))
      XCTAssertFalse(request.httpShouldHandleCookies)
      let payload = JSON(try JSONSerialization.jsonObject(with: XCTUnwrap(request.httpBody)))
      XCTAssertEqual(payload["context"]?["client"]?["hl"]?.string, "fr")
      XCTAssertNil(payload["context"]?["client"]?["gl"], "General search lets YouTube use the connection's region")
      XCTAssertEqual(request.value(forHTTPHeaderField: "Accept-Language"), "fr,en-US;q=0.8,en;q=0.7")
    }
    XCTAssertEqual(sent[2].value(forHTTPHeaderField: "Cookie"), "SAPISID=fixture-expired-session")
    XCTAssertNotNil(sent[2].value(forHTTPHeaderField: "Authorization"), "Account-aware browsing keeps its explicit session")
  }
  func testYouTubeAccountRequestsUseConfirmedChannelAndKeepPublicSearchSeparate() async throws {
    let requests = CatalogueRequestProbe()
    let identity = YouTubeSessionIdentity(pageID: "brand-channel", dataSyncID: "account||other",
      authUser: "2", visitorData: "channel-visitor", clientVersion: "1.20261113.00.00")
    let client = InnertubeClient(requestData: { request in
      await requests.record(request)
      return (Data("{}".utf8), HTTPURLResponse(url: request.url!, statusCode: 200,
        httpVersion: nil, headerFields: nil)!)
    }, sessionCookie: { "NOT-SAPISID=ignore; __Secure-1PAPISID=usable" }, sessionIdentity: { identity })
    _ = try await client.search("Title", filter: .songs)
    try await client.ratePlaylist("VLOLAKfixture", saved: true)
    let sent = await requests.requests
    XCTAssertEqual(sent.count, 2)
    let search = sent[0]
    XCTAssertNil(search.value(forHTTPHeaderField: "X-Goog-PageId"))
    XCTAssertNil(search.value(forHTTPHeaderField: "X-Goog-Visitor-Id"))
    let write = sent[1]
    XCTAssertEqual(write.url?.path, "/youtubei/v1/like/like")
    XCTAssertEqual(write.value(forHTTPHeaderField: "X-Goog-PageId"), "brand-channel")
    XCTAssertEqual(write.value(forHTTPHeaderField: "X-Goog-AuthUser"), "2")
    XCTAssertEqual(write.value(forHTTPHeaderField: "X-Goog-Visitor-Id"), "channel-visitor")
    XCTAssertEqual(write.value(forHTTPHeaderField: "X-YouTube-Client-Version"), "1.20261113.00.00")
    XCTAssertTrue(write.value(forHTTPHeaderField: "Authorization")?.hasPrefix("SAPISIDHASH ") == true)
    let payload = JSON(try JSONSerialization.jsonObject(with: XCTUnwrap(write.httpBody)))
    XCTAssertEqual(payload["context"]?["user"]?["onBehalfOfUser"]?.string, "brand-channel")
    XCTAssertEqual(payload["target"]?["playlistId"]?.string, "OLAKfixture")
  }
  func testYouTubeLocalesMatchUpstreamScriptAndLegacyLanguageRules() {
    for (input, language, region) in [("zh-Hans-CN", "zh-CN", "SG"), ("zh_HK", "zh-TW", "TW"),
      ("zh-Hant-CN", "zh-TW", "TW"), ("zh", "zh-CN", "SG"), ("iw-IL", "he", "US"),
      ("in-ID", "id", "US"), ("ji", "yi", "US"), ("fr-FR", "fr", "US"), ("", "en", "US")] {
      let locale = InnertubeLocale(input)
      XCTAssertEqual(locale.language, language, input)
      XCTAssertEqual(locale.region, region, input)
    }
    XCTAssertNil(InnertubeLocale("pt-BR").searchRegion)
    XCTAssertEqual(InnertubeLocale("zh-TW").searchRegion, "TW")
  }

  func testCatalogueRequestsNeverUseImplicitCookiesAndAForbiddenResponseIsNotRepeated() async throws {
    let requests = CatalogueRequestProbe()
    let client = InnertubeClient(requestData: { request in
      await requests.record(request)
      let response = HTTPURLResponse(url: request.url!, statusCode: 403, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "application/json"])!
      return (Data("{\"error\":{\"status\":\"PERMISSION_DENIED\"}}".utf8), response)
    })
    do {
      _ = try await client.search("A known recording", filter: .songs)
      XCTFail("A forbidden catalogue request must remain a failure")
    } catch NetworkError.http(let status) { XCTAssertEqual(status, 403) }
    let sent = await requests.requests
    XCTAssertEqual(sent.count, 1, "A refusal must not be turned into an unlimited retry loop")
    let request = try XCTUnwrap(sent.first)
    XCTAssertFalse(request.httpShouldHandleCookies)
    XCTAssertEqual(request.url?.path, "/youtubei/v1/search")
    let payload = JSON(try JSONSerialization.jsonObject(with: XCTUnwrap(request.httpBody)))
    XCTAssertEqual(payload["query"]?.string, "A known recording")
    XCTAssertEqual(payload["context"]?["client"]?["clientName"]?.string, "WEB_REMIX")
  }
  func testCatalogueReadsRetryConnectionLossButSurfaceTheServersResponse() async throws {
    let requests = CatalogueRequestProbe()
    let cookie = "SAPISID=; __Secure-1PAPISID=fixture-first-party"
    let client = InnertubeClient(requestData: { request in
      await requests.record(request)
      if await requests.requests.count == 1 { throw URLError(.networkConnectionLost) }
      let response = HTTPURLResponse(url: request.url!, statusCode: 400, httpVersion: nil,
        headerFields: nil)!
      return (Data("{}".utf8), response)
    }, sessionCookie: { cookie })
    do {
      _ = try await client.browse("FEmusic_home")
      XCTFail("The catalogue's response should be surfaced")
    } catch NetworkError.http(let status) { XCTAssertEqual(status, 400) }
    let sent = await requests.requests
    XCTAssertEqual(sent.count, 2)
    for request in sent {
      XCTAssertEqual(request.value(forHTTPHeaderField: "Cookie"), cookie)
      XCTAssertTrue(request.value(forHTTPHeaderField: "Authorization")?.hasPrefix("SAPISIDHASH ") == true)
    }
  }
  func testCatalogueDoesNotReplayAnAccountWriteAfterConnectionLoss() async throws {
    let requests = CatalogueRequestProbe()
    let client = InnertubeClient(requestData: { request in
      await requests.record(request)
      throw URLError(.networkConnectionLost)
    }, sessionCookie: { "SAPISID=fixture" })
    do {
      try await client.rate("test", status: "LIKE")
      XCTFail("A disconnected account write should surface the transport error")
    } catch let error as URLError { XCTAssertEqual(error.code, .networkConnectionLost) }
    let sent = await requests.requests
    XCTAssertEqual(sent.count, 1)
  }
  func testAccountVerificationRetriesTheConnectionButRejectsAGuestPage() async throws {
    let requests = CatalogueRequestProbe()
    let guestPage = Data("""
      {
        "responseContext": { "mainAppWebResponseContext": { "loggedOut": true } },
        "activeAccountHeaderRenderer": { "accountName": { "simpleText": "Old account" } }
      }
      """.utf8)
    let client = InnertubeClient(requestData: { request in
      await requests.record(request)
      if await requests.requests.count == 1 { throw URLError(.networkConnectionLost) }
      let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil,
        headerFields: nil)!
      return (guestPage, response)
    }, sessionCookie: { "SAPISID=fixture" })
    do {
      _ = try await client.accountMenu()
      XCTFail("A guest page cannot verify a connected account")
    } catch NetworkError.accountSessionExpired {}
    let paths = await requests.requests.map { $0.url?.path }
    XCTAssertEqual(paths, Array(repeating: "/youtubei/v1/account/account_menu", count: 2))
  }
  func testNewMusicKeepsAvailableShelvesWhenItsChartsRequestIsForbidden() async throws {
    let catalogue: [String: Any] = [
      "musicCarouselShelfRenderer": [
        "header": ["title": ["text": "New albums"]],
        "contents": [["musicTwoRowItemRenderer": [
          "title": ["runs": [["text": "New release"]]],
          "navigationEndpoint": ["browseEndpoint": ["browseId": "MPREnewrelease"]],
        ]]],
      ],
    ]
    let data = try JSONSerialization.data(withJSONObject: catalogue)
    let client = InnertubeClient(requestData: { request in
      let payload = JSON(try JSONSerialization.jsonObject(with: request.httpBody ?? Data()))
      let isExplore = payload["browseId"]?.string == "FEmusic_explore"
      let response = HTTPURLResponse(url: request.url!, statusCode: isExplore ? 200 : 403,
        httpVersion: nil, headerFields: nil)!
      return (isExplore ? data : Data("{}".utf8), response)
    }, sessionCookie: { nil })
    let shelves = try await MusicRepository(api: client).explore()
    XCTAssertEqual(shelves.flatMap(\.items).map(\.browseId), ["MPREnewrelease"])
  }
  func testJSONLookupSkipsNonStringMatchesAndKeepsDocumentOrder() {
    let document = JSON.array([
      .object(["videoId": .number(12)]),
      .object(["container": .object(["videoId": .string("first-recording")])]),
      .object(["videoId": .string("second-recording")]),
    ])
    XCTAssertEqual(document.values(named: "videoId").count, 3)
    XCTAssertEqual(document.values(named: "videoId").compactMap(\.string), ["first-recording", "second-recording"])
    XCTAssertEqual(document.firstString(named: "videoId"), "first-recording")
    XCTAssertNil(document.firstString(named: "missing"))
  }

  func testLargeCatalogueFirstStringLookupCost() {
    let document = JSON.array((0..<10000).map { index in
      .object(["watchEndpoint": .object(["videoId": .string("recording-\(index)")]),
        "menu": .array([.object(["text": .string("Menu \(index)")])])])
    })
    let clock = ContinuousClock()
    let started = clock.now
    var correct = true
    for _ in 0..<50 { correct = correct && document.firstString(named: "videoId") == "recording-0" }
    let elapsed = started.duration(to: clock.now)
    XCTAssertTrue(correct)
    XCTAssertEqual(document.values(named: "videoId").count, 10000)
    print("CATALOGUE_JSON_FIRST_LOOKUP rows=10000 iterations=50 elapsed=\(elapsed)")
  }

  func testVideoSourceMetadataOverridesSquareArtAndNeverBorrowsAnotherMenuEndpoint() {
    func endpoint(_ id: String, _ type: String) -> [String: Any] {
      ["videoId": id, "watchEndpointMusicSupportedConfigs": ["watchEndpointMusicConfig": ["musicVideoType": type]]]
    }
    func row(_ id: String, _ type: String) -> [String: Any] {
      ["title": ["runs": [["text": "Track"]]],
        "subtitle": ["runs": [["text": "Artist"]]],
        "navigationEndpoint": ["watchEndpoint": endpoint(id, type)],
        "thumbnailRenderer": ["musicThumbnailRenderer": ["thumbnail": ["thumbnails": [
          ["url": "https://example.test/square.jpg", "width": 500, "height": 500]]]]],
        "menu": ["watchEndpoint": endpoint("another-video", "MUSIC_VIDEO_TYPE_OMV")]]
    }
    let root = JSON(["contents": [
      ["musicTwoRowItemRenderer": row("audio", "MUSIC_VIDEO_TYPE_ATV")],
      ["musicTwoRowItemRenderer": row("clip", "MUSIC_VIDEO_TYPE_OMV")]]])
    XCTAssertEqual(InnertubeParser.search(root, filter: .songs).compactMap(\.track).map(\.id), ["audio"])
    let videos = InnertubeParser.search(root, filter: .videos).compactMap(\.track)
    XCTAssertEqual(videos.map(\.id), ["clip"])
    XCTAssertEqual(videos.first?.musicVideoType, "MUSIC_VIDEO_TYPE_OMV")
  }

  func testAudioEditionSelectionRejectsClipsCoversRemixesAndCleanReplacements() {
    var clip = Song(videoId: "clip", title: "Known Song (Official Video)", artist: "Artist",
      durationText: "4:45", albumName: "Album (Video Album)", videoThumbnail: false, isExplicit: true,
      musicVideoType: "MUSIC_VIDEO_TYPE_OMV")
    let audio = Song(videoId: "audio", title: "Known Song", artist: "Artist", durationText: "3:30",
      albumName: "Album", albumBrowseId: "MPREalbum", isExplicit: true, musicVideoType: "MUSIC_VIDEO_TYPE_ATV")
    var wrongArtist = audio; wrongArtist.artist = "Cover artist"
    var remix = audio; remix.title += " (Remix)"
    var clean = audio; clean.isExplicit = false
    XCTAssertTrue(clip.isMusicVideo)
    XCTAssertNil(AudioEditionPolicy.preferred(clip, among: [clip, wrongArtist, remix, clean]))
    XCTAssertEqual(AudioEditionPolicy.preferred(clip, among: [clip, wrongArtist, clean, audio])?.id, audio.id)
    clip.musicVideoType = nil
    XCTAssertTrue(AudioEditionPolicy.needsAudioReplacement(clip), "Legacy imports retain their Video Album evidence")
    XCTAssertEqual(AudioEditionPolicy.preferred(clip, among: [audio])?.id, audio.id)
    var studio = audio; studio.musicVideoType = nil; studio.isExplicit = false
    var wrongLength = audio; wrongLength.durationText = "4:30"
    XCTAssertNil(AudioEditionPolicy.preferred(studio, among: [wrongLength]))
    XCTAssertEqual(AudioEditionPolicy.preferred(studio, among: [audio])?.isExplicit, true)
    var landscape = audio; landscape.videoThumbnail = true
    XCTAssertEqual(AudioEditionPolicy.preferred(studio, among: [landscape])?.id, audio.id)
  }
  @MainActor
  func testNativeLocalImportPreservesTheAudioAndPersistsOnlySuccessfulFiles() async throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let source = folder.appendingPathComponent("Imported audio.caf")
    let format = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 1))
    let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 2048))
    buffer.frameLength = buffer.frameCapacity
    do {
      let file = try AVAudioFile(forWriting: source, settings: format.settings)
      try file.write(from: buffer)
    }
    let state = folder.appendingPathComponent("state.json")
    let app = AppModel(stateURL: state, scrobblePreferences: nil)
    defer {
      for song in app.localSongs {
        if let name = song.localFile {
          let file = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent(name)
          try? FileManager.default.removeItem(at: file)
        }
      }
      try? FileManager.default.removeItem(at: folder)
    }
    let failures = await app.importLocalFiles([source, folder.appendingPathComponent("Missing.caf")])
    XCTAssertEqual(failures.count, 1)
    let imported = try XCTUnwrap(app.localSongs.first)
    XCTAssertEqual(app.localSongs.count, 1)
    XCTAssertTrue(imported.isLocal)
    let copied = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
      .appendingPathComponent(try XCTUnwrap(imported.localFile))
    XCTAssertEqual(try Data(contentsOf: copied), try Data(contentsOf: source))
    let restored = AppModel(stateURL: state, scrobblePreferences: nil)
    XCTAssertEqual(restored.localSongs.map(\.id), [imported.id])
    XCTAssertEqual(restored.browsingMusicLibrary.songs.map(\.id), [imported.id])
  }

  @MainActor
  func testDownloadProgressNeverUsesALibraryNoticeIncludingLaterPages() async throws {
    let state = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let app = AppModel(stateURL: state, scrobblePreferences: nil, networkMetered: { false },
      cacheArtwork: { _ in nil }, downloadAudio: { _, _ in
        try await Task.sleep(for: .seconds(10))
        throw URLError(.cancelled)
      })
    defer {
      for id in Array(app.downloadSongs.keys) { app.cancelDownload(id) }
      try? FileManager.default.removeItem(at: state)
    }
    let first = Song(videoId: "notice-one", title: "One", artist: "Artist")
    let second = Song(videoId: "notice-two", title: "Two", artist: "Artist")
    let local = Song(videoId: "local-notice", title: "Local", artist: "Artist", localFile: "fixture.m4a")
    XCTAssertFalse(app.download(local))
    XCTAssertNil(app.libraryNotice)
    XCTAssertTrue(app.download(first))
    XCTAssertNil(app.libraryNotice)
    XCTAssertFalse(app.download(first))
    XCTAssertNil(app.libraryNotice)
    app.libraryNotice = nil
    let page = DetailPage(browseId: "notice-release", title: "Release", subtitle: "Artist", kind: .album,
      songs: [first, second], sections: [], continuation: "more")
    try await app.downloadAll(page) { _, _ in
      await MainActor.run {
        XCTAssertNil(app.libraryNotice)
      }
      return ([second, Song(videoId: "notice-three", title: "Three", artist: "Artist")], nil)
    }
    XCTAssertNil(app.libraryNotice, "A later page must not restart a dismissed batch notice")
    XCTAssertEqual(app.downloadSongs.count, 3)
    XCTAssertTrue(app.musicLibrary.songs.isEmpty)
  }

  @MainActor
  func testEffectsShortcutMigratesAndPersistsWithoutRemovingLibraryOrOtherSettings() throws {
    let state = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: state) }
    var old = Settings()
    old.theme = .light
    old.lyricsOffsetMs = 240
    var json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(old)) as? [String: Any])
    json.removeValue(forKey: "playerEffectsButton")
    let migrated = try JSONDecoder().decode(Settings.self, from: JSONSerialization.data(withJSONObject: json))
    XCTAssertTrue(migrated.showsPlayerEffects)
    let app = AppModel(stateURL: state, scrobblePreferences: nil, sessionIsSignedIn: { false })
    app.settings = migrated
    let song = Song(videoId: "effects-shortcut-keep", title: "Keep this song", artist: "Artist")
    app.addToMusicLibrary(song)
    for enabled in [false, true] {
      app.settings.playerEffectsButton = enabled
      app.save()
      let restored = AppModel(stateURL: state, scrobblePreferences: nil, sessionIsSignedIn: { false })
      XCTAssertEqual(restored.settings.showsPlayerEffects, enabled)
      XCTAssertEqual(restored.settings.theme, .light)
      XCTAssertEqual(restored.settings.lyricsOffsetMs, 240)
      XCTAssertTrue(restored.musicLibrary.contains(song.id))
    }
  }

  @MainActor
  func testAccentColorMigratesPersistsAndResetsWithoutChangingLibraryOrPlaybackSettings() throws {
    let state = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: state) }
    var old = Settings()
    old.theme = .light
    old.autoplay = false
    old.lyricsOffsetMs = 120
    var json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(old)) as? [String: Any])
    json.removeValue(forKey: "accentColor")
    let migrated = try JSONDecoder().decode(Settings.self, from: JSONSerialization.data(withJSONObject: json))
    XCTAssertNil(migrated.accentColor)
    let app = AppModel(stateURL: state, scrobblePreferences: nil, sessionIsSignedIn: { false })
    app.settings = migrated
    let track = Song(videoId: "keep-library", title: "Saved", artist: "Artist")
    app.addToMusicLibrary(track)
    for color in [Color.purple, .green, .orange, .pink] {
      let chosen = try XCTUnwrap(AppAccentColor(color: color))
      app.settings.accentColor = chosen
      app.save()
      let restored = AppModel(stateURL: state, scrobblePreferences: nil, sessionIsSignedIn: { false })
      XCTAssertEqual(restored.settings.accentColor, chosen)
      for style in [UIUserInterfaceStyle.light, .dark] {
        let traits = UITraitCollection(userInterfaceStyle: style)
        let tint = UIColor(restored.accentColor).resolvedColor(with: traits)
        let displayed = try XCTUnwrap(AppAccentColor(color: Color(uiColor: tint)))
        let source = [chosen.red, chosen.green, chosen.blue]
        let shown = [displayed.red, displayed.green, displayed.blue]
        let sourceSpan = source.max()! - source.min()!
        let shownSpan = shown.max()! - shown.min()!
        XCTAssertGreaterThan(shownSpan, 0.03)
        XCTAssertEqual((shown[0] - shown[1]) / shownSpan, (source[0] - source[1]) / sourceSpan, accuracy: 0.0001)
        XCTAssertEqual((shown[1] - shown[2]) / shownSpan, (source[1] - source[2]) / sourceSpan, accuracy: 0.0001)
        let background = UIColor.secondarySystemBackground.resolvedColor(with: traits)
        let backgroundColor = try XCTUnwrap(AppAccentColor(color: Color(uiColor: background)))
        func luminance(_ color: AppAccentColor) -> Double {
          let linear = [color.red, color.green, color.blue].map {
            $0 <= 0.04045 ? $0 / 12.92 : pow(($0 + 0.055) / 1.055, 2.4)
          }
          return linear[0] * 0.2126 + linear[1] * 0.7152 + linear[2] * 0.0722
        }
        let foregroundLuma = luminance(displayed)
        let backgroundLuma = luminance(backgroundColor)
        XCTAssertGreaterThanOrEqual((max(foregroundLuma, backgroundLuma) + 0.05)
          / (min(foregroundLuma, backgroundLuma) + 0.05), 4.5)
      }
      XCTAssertEqual(restored.settings.theme, .light)
      XCTAssertFalse(restored.settings.autoplay)
      XCTAssertEqual(restored.settings.lyricsOffsetMs, 120)
      XCTAssertTrue(restored.musicLibrary.contains(track.id))
    }
    app.settings.accentColor = nil
    app.save()
    let restored = AppModel(stateURL: state, scrobblePreferences: nil, sessionIsSignedIn: { false })
    XCTAssertNil(restored.settings.accentColor)
    XCTAssertEqual(restored.accentColor, .blue)
    XCTAssertTrue(restored.musicLibrary.contains(track.id))
  }

  @MainActor
  func testWiFiOnlyDownloadAdmissionMatchesAndroidAndCanRetryAfterOptOut() async throws {
    let state = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let began = expectation(description: "explicit mobile-data retry started")
    let app = AppModel(stateURL: state, scrobblePreferences: nil, networkMetered: { true },
      cacheArtwork: { _ in XCTFail("No artwork should be fetched for a refused download"); return nil },
      downloadAudio: { _, _ in
        began.fulfill()
        let temp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".m4a")
        try Data([1, 2, 3]).write(to: temp)
        return temp
      })
    defer {
      try? FileManager.default.removeItem(at: state)
      for record in app.downloads { try? FileManager.default.removeItem(at: record.fileURL) }
    }
    let song = Song(videoId: "network-policy-fixture", title: "Exact recording", artist: "Artist")
    XCTAssertNil(app.settings.wifiOnlyDownloads)
    XCTAssertFalse(app.downloadsAllowedNow, "Default is Wi-Fi only, including settings saved before this preference existed")
    app.download(song)
    XCTAssertEqual(app.downloadStates[song.id], .failed(AppModel.wifiOnlyDownloadRefusal))
    XCTAssertNil(app.libraryNotice, "A refused request must not announce a started download")
    XCTAssertTrue(app.downloads.isEmpty)
    let album = DetailPage(browseId: "album", title: "Album", subtitle: "", kind: .album, songs: [song], sections: [], continuation: "unused")
    do {
      try await app.downloadAll(album) { _, _ in XCTFail("A refusal must not request more album pages"); return ([], nil) }
      XCTFail("Mobile data must be refused for Download all too")
    } catch { XCTAssertTrue(error.localizedDescription.contains("limited to Wi-Fi")) }
    XCTAssertTrue(app.downloadCollections.isEmpty)
    app.settings.wifiOnlyDownloads = false
    app.save()
    XCTAssertTrue(app.downloadsAllowedNow)
    app.retryDownload(song.id)
    await fulfillment(of: [began], timeout: 3)
    let deadline = ContinuousClock.now.advanced(by: .seconds(3))
    while app.downloadStates[song.id] != .complete && ContinuousClock.now < deadline {
      try await Task.sleep(for: .milliseconds(10))
    }
    XCTAssertEqual(app.downloadStates[song.id], .complete)
    XCTAssertEqual(app.downloads.first?.song.id, song.id)
    let restored = AppModel(stateURL: state, scrobblePreferences: nil, networkMetered: { true })
    XCTAssertEqual(restored.settings.wifiOnlyDownloads, false)
    XCTAssertTrue(restored.downloadsAllowedNow)
    for network: Bool? in [false, nil] {
      let allowed = AppModel(stateURL: URL(fileURLWithPath: "/tmp/wifi-admission-" + UUID().uuidString),
        scrobblePreferences: nil, networkMetered: { network })
      XCTAssertTrue(allowed.downloadsAllowedNow, "Android only refuses an explicitly metered path")
    }
  }

  func testYouTubeAccountParserUsesTheActiveHeaderAndPreservesHandleAndAvatar() throws {
    let response = JSON(["actions": [["openPopupAction": ["popup": [
      "activeAccountHeaderRenderer": [
        "accountName": ["runs": [["text": "Référence"], ["text": " Music"]]],
        "email": ["simpleText": ""], "channelHandle": ["runs": [["text": "@reference"]]],
        "accountPhoto": ["thumbnails": [["url": "https://example.test/small"], ["url": "//example.test/large"]]]
      ]]]]]])
    let account = try XCTUnwrap(InnertubeParser.account(response))
    XCTAssertEqual(account.name, "Référence Music")
    XCTAssertEqual(account.email, "@reference")
    XCTAssertEqual(account.thumbnailURL?.absoluteString, "https://example.test/large")
    let email = JSON(["activeAccountHeaderRenderer": ["accountName": ["simpleText": "Personal"], "email": ["simpleText": "person@example.test"], "channelHandle": ["simpleText": "@ignored"]]])
    XCTAssertEqual(InnertubeParser.account(email)?.email, "person@example.test")
    XCTAssertNil(InnertubeParser.account(JSON(["accountName": ["simpleText": "Not the active header"]])))
    XCTAssertNil(InnertubeParser.account(JSON(["activeAccountHeaderRenderer": ["accountName": ["simpleText": "  "]]])))
    XCTAssertNil(InnertubeParser.account(email)?.thumbnailURL)
  }

  @MainActor
  func testAccountProfileDropsThePreviousSessionsLateResponseAndNeverLoadsForGuests() async throws {
    let oldStarted = expectation(description: "old request started")
    let newStarted = expectation(description: "new request started")
    let requests = DeferredAccountProfiles()
    let app = AppModel(stateURL: URL(fileURLWithPath: "/tmp/account-profile-" + UUID().uuidString),
      scrobblePreferences: nil, accountRequest: {
        await requests.load { index in (index == 1 ? oldStarted : newStarted).fulfill() }
      }, sessionIsSignedIn: { true })
    let first = Task { await app.loadAccount() }
    await fulfillment(of: [oldStarted], timeout: 3)
    XCTAssertTrue(app.accountProfileLoading)
    app.invalidateAccountSession()
    XCTAssertFalse(app.accountProfileLoading)
    let second = Task { await app.loadAccount() }
    await fulfillment(of: [newStarted], timeout: 3)
    await requests.finish(1, profile: YouTubeAccount(name: "Old", email: "@old", thumbnailURL: nil))
    await first.value
    XCTAssertNil(app.accountProfile)
    XCTAssertTrue(app.accountProfileLoading, "The stale completion must not clear the new session's loading state")
    await requests.finish(2, profile: YouTubeAccount(name: "New", email: "@new", thumbnailURL: nil))
    await second.value
    XCTAssertEqual(app.accountProfile?.name, "New")
    XCTAssertFalse(app.accountProfileLoading)
    let guest = AppModel(stateURL: URL(fileURLWithPath: "/tmp/account-guest-" + UUID().uuidString),
      scrobblePreferences: nil, accountRequest: { XCTFail("Guests must not request a profile"); throw URLError(.userAuthenticationRequired) }, sessionIsSignedIn: { false })
    await guest.loadAccount()
    XCTAssertNil(guest.accountProfile)
    XCTAssertNil(guest.accountProfileError)
    let failed = AppModel(stateURL: URL(fileURLWithPath: "/tmp/account-error-" + UUID().uuidString),
      scrobblePreferences: nil, accountRequest: { throw URLError(.notConnectedToInternet) }, sessionIsSignedIn: { true })
    await failed.loadAccount()
    XCTAssertNotNil(failed.accountProfileError)
    XCTAssertFalse(failed.accountProfileLoading)
  }

  @MainActor
  func testYouTubeSessionOnlyCapturesCookiesValidForTheMusicOrigin() {
    for domain in [".youtube.com", "music.youtube.com", ".MUSIC.YOUTUBE.COM"] {
      XCTAssertTrue(LoginWebView.isMusicCookieDomain(domain), domain)
    }
    for domain in ["youtube.com", "www.youtube.com", "accounts.google.com", "music.youtube.com.example.test"] {
      XCTAssertFalse(LoginWebView.isMusicCookieDomain(domain), domain)
    }
  }

  func testListenBrainzPlaybackEventsMatchAndroidAcrossBufferingPauseSkipRepeatAndEnd() throws {
    var session = ListenBrainzPlaybackSession()
    let first = Song(videoId: "first", title: "First", artist: "Artist")
    let second = Song(videoId: "second", title: "Second", artist: "Artist")
    let start = Date(timeIntervalSince1970: 1_790_000_000)
    XCTAssertNil(session.observe(first, audible: false, position: 0, duration: 240, now: start))
    XCTAssertNil(session.finish(position: 0, duration: 240, now: start))
    let playing = try XCTUnwrap(session.observe(first, audible: true, position: 0, duration: 240, now: start))
    XCTAssertTrue(playing.playingNow)
    XCTAssertEqual(playing.startedAt, start)

    XCTAssertNil(session.observe(first, audible: true, position: 180, duration: 240, now: start.addingTimeInterval(180)))
    session.pause()
    XCTAssertNil(session.observe(first, audible: false, position: 180, duration: 240))
    let resumed = try XCTUnwrap(session.observe(first, audible: true, position: 180, duration: 240, now: start.addingTimeInterval(200)))
    XCTAssertEqual(resumed.startedAt, start)
    XCTAssertTrue(resumed.playingNow)
    session.discard()
    XCTAssertNil(session.finish(position: 180, duration: 240))
    let nextStart = start.addingTimeInterval(205)
    XCTAssertNotNil(session.observe(second, audible: true, position: 0, duration: 0, now: nextStart))
    XCTAssertNil(session.observe(second, audible: true, position: 210, duration: 215, now: nextStart.addingTimeInterval(210)))
    let completed = try XCTUnwrap(session.finish(position: 215, duration: 215, now: nextStart.addingTimeInterval(215)))
    XCTAssertEqual(completed.song.id, second.id)
    XCTAssertFalse(completed.playingNow)
    XCTAssertEqual(completed.duration, 215)
    XCTAssertEqual(completed.startedAt, nextStart)
    XCTAssertNil(session.finish(position: 215, duration: 215))
    let repeatedAt = nextStart.addingTimeInterval(216)
    XCTAssertNotNil(session.observe(second, audible: true, position: 0, duration: 215, now: repeatedAt))
    let stopped = try XCTUnwrap(session.finish(position: 15, duration: 215, now: repeatedAt.addingTimeInterval(15)))
    XCTAssertEqual(stopped.startedAt, repeatedAt)
    XCTAssertFalse(stopped.playingNow)
    XCTAssertNil(session.observe(nil, audible: false, position: 0, duration: 0))
  }

  func testListenBrainzPayloadMatchesAndroidForUnknownDurationAndArtistCredits() throws {
    var song = Song(videoId: "exact-recording", title: "Title \"quoted\"", artist: "Lead & Guest", albumName: " ")
    let start = Date(timeIntervalSince1970: 1_790_000_000)
    func payload(playing: Bool, duration: Double?, primary: Bool) throws -> [String: Any] {
      let request = try XCTUnwrap(ListenBrainzRequest.make(song, token: "  fixture-token \n", playingNow: playing, startedAt: start, endedAt: start.addingTimeInterval(180), position: 2.5, duration: duration, primaryArtistOnly: primary))
      XCTAssertEqual(request.url?.absoluteString, "https://api.listenbrainz.org/1/submit-listens")
      XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Token fixture-token")
      XCTAssertEqual(request.httpMethod, "POST")
      return try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(request.httpBody)) as? [String: Any])
    }
    let playing = try payload(playing: true, duration: nil, primary: false)
    XCTAssertEqual(playing["listen_type"] as? String, "playing_now")
    let playingEntry = try XCTUnwrap((playing["payload"] as? [[String: Any]])?.first)
    XCTAssertNil(playingEntry["listened_at"])
    let metadata = try XCTUnwrap(playingEntry["track_metadata"] as? [String: Any])
    XCTAssertEqual(metadata["artist_name"] as? String, "Lead & Guest")
    XCTAssertEqual(metadata["track_name"] as? String, song.title)
    XCTAssertNil(metadata["release_name"])
    let info = try XCTUnwrap(metadata["additional_info"] as? [String: Any])
    XCTAssertNil(info["duration_ms"])
    XCTAssertEqual(info["position_ms"] as? Int, 2500)
    song.albumName = "Exact Album"
    let finished = try payload(playing: false, duration: 235.25, primary: true)
    XCTAssertEqual(finished["listen_type"] as? String, "single")
    let finishedEntry = try XCTUnwrap((finished["payload"] as? [[String: Any]])?.first)
    XCTAssertEqual(finishedEntry["listened_at"] as? Int, 1_790_000_000)
    let finishedMetadata = try XCTUnwrap(finishedEntry["track_metadata"] as? [String: Any])
    XCTAssertEqual(finishedMetadata["artist_name"] as? String, "Lead")
    XCTAssertEqual(finishedMetadata["release_name"] as? String, "Exact Album")
    let finishedInfo = try XCTUnwrap(finishedMetadata["additional_info"] as? [String: Any])
    XCTAssertEqual(finishedInfo["duration_ms"] as? Int, 235250)
    XCTAssertEqual(finishedInfo["start_ms"] as? Int, 1_790_000_000_000)
    XCTAssertEqual(finishedInfo["end_ms"] as? Int, 1_790_000_180_000)
    XCTAssertNil(finishedInfo["position_ms"])
    for (credit, expected) in [("AC/DC", "AC/DC"), ("Earth, Wind & Fire", "Earth"), ("Lead ＆ Guest", "Lead"), ("R&B Artist", "R&B Artist"), (", Guest", ", Guest")] {
      XCTAssertEqual(ListenBrainzRequest.primaryArtist(credit), expected)
    }
    XCTAssertEqual(song.artist, "Lead & Guest")
    XCTAssertNil(try ListenBrainzRequest.make(song, token: "  ", playingNow: true, startedAt: start, endedAt: start, position: 0, duration: nil, primaryArtistOnly: false))
    for invalid in [0.0, -1, Double.nan, Double.infinity] {
      let result = try payload(playing: true, duration: invalid, primary: false)
      let entry = try XCTUnwrap((result["payload"] as? [[String: Any]])?.first)
      let meta = try XCTUnwrap(entry["track_metadata"] as? [String: Any])
      XCTAssertNil((meta["additional_info"] as? [String: Any])?["duration_ms"])
    }
  }

  @MainActor
  func testListenBrainzPreferencesMigrateAndPersistWithoutChangingOtherSettings() throws {
    let suite = "listenbrainz-tests-" + UUID().uuidString
    let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    let state = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { defaults.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: state) }
    var old = Settings()
    old.listenBrainzToken = "existing-token"
    old.listenBrainzEnabled = true
    old.scrobblePercent = 0.65
    old.theme = .light
    var json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(old)) as? [String: Any])
    json.removeValue(forKey: "listenBrainzPrimaryArtistOnly")
    let migrated = try JSONDecoder().decode(Settings.self, from: JSONSerialization.data(withJSONObject: json))
    XCTAssertFalse(migrated.listenBrainzPrimaryArtistOnly ?? false)
    XCTAssertEqual(migrated.listenBrainzToken, "existing-token")
    let app = AppModel(stateURL: state, scrobblePreferences: defaults)
    app.settings = migrated
    app.settings.listenBrainzPrimaryArtistOnly = true
    app.save()
    let restored = AppModel(stateURL: state, scrobblePreferences: defaults)
    XCTAssertEqual(restored.settings.listenBrainzPrimaryArtistOnly, true)
    XCTAssertEqual(restored.settings.scrobblePercent, 0.65)
    XCTAssertEqual(restored.settings.theme, .light)
    XCTAssertTrue(defaults.bool(forKey: "listenbrainz_primary_artist"))
    XCTAssertEqual(defaults.string(forKey: "listenbrainz_token"), "existing-token")
    restored.settings.listenBrainzEnabled = false
    restored.save()
    XCTAssertFalse(defaults.bool(forKey: "listenbrainz_enabled"))
    XCTAssertEqual(restored.settings.listenBrainzToken, "existing-token")
  }

  func testListenBrainzSubmissionSurfacesServerFailureWithoutSendingEmptyCredentials() async throws {
    let song = Song(videoId: "test", title: "Title", artist: "Artist")
    let refused = ScrobbleService(send: { request in
      (Data(), HTTPURLResponse(url: request.url!, statusCode: 401, httpVersion: nil, headerFields: nil)!)
    })
    do { try await refused.submit(song, token: "fixture", playingNow: true); XCTFail("401 must fail") }
    catch { XCTAssertTrue(error is NetworkError) }
    let unused = ScrobbleService(send: { _ in XCTFail("Empty token must not leave the device"); throw URLError(.badURL) })
    try await unused.submit(song, token: "  ", playingNow: false)
  }

  @MainActor
  func testAudioCacheClearKeepsOfflineFilesAndCanCacheAgainAfterSystemPurge() throws {
    let manager = FileManager.default
    let base = manager.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    defer { try? manager.removeItem(at: base) }
    let root = base.appendingPathComponent("Caches/Audio", isDirectory: true)
    let cache = AudioCacheStore(root: root)
    let source = base.appendingPathComponent("imported.m4a")
    let download = base.appendingPathComponent("download.m4a")
    let data = Data([1, 2, 3, 4])
    try data.write(to: source)
    try data.write(to: download)
    _ = try cache.storeCopy(temp: source, id: "first-track", mime: "audio/mp4")
    XCTAssertNotNil(cache.file(for: "first-track"))
    try cache.clear()
    XCTAssertNil(cache.file(for: "first-track"))
    XCTAssertTrue(manager.fileExists(atPath: root.path))
    XCTAssertEqual(try Data(contentsOf: source), data)
    XCTAssertEqual(try Data(contentsOf: download), data)
    _ = try cache.storeCopy(temp: source, id: "second-track", mime: "audio/mp4")
    XCTAssertEqual(try Data(contentsOf: XCTUnwrap(cache.file(for: "second-track"))), data)

    try manager.removeItem(at: root)
    _ = try cache.storeCopy(temp: source, id: "after-purge", mime: "audio/mp4")
    XCTAssertEqual(try Data(contentsOf: XCTUnwrap(cache.file(for: "after-purge"))), data)
    try manager.removeItem(at: root)
    let moved = base.appendingPathComponent("temporary.m4a")
    try data.write(to: moved)
    _ = try cache.store(temp: moved, id: "moved-track", mime: "audio/mp4")
    XCTAssertNotNil(cache.file(for: "moved-track"))
    XCTAssertFalse(manager.fileExists(atPath: moved.path))
    try cache.clear()
    try cache.clear()
    XCTAssertTrue(manager.fileExists(atPath: root.path))
  }
  @MainActor
  func testPlaylistManagementRequiresConfirmedOwnershipAndKeepsOfflineCopy() async throws {
    let calls = AccountPlaylistCallLog()
    let operations = AccountPlaylistOperations(
      list: { [AccountPlaylist(id: "own", title: "Original", subtitle: "", thumbnailURL: nil), AccountPlaylist(id: "saved", title: "Saved", subtitle: "", thumbnailURL: nil)] },
      create: { _, _ in "unused" }, add: { _, _ in },
      ownership: { id in await calls.record("owner:" + id); return id == "VLown" },
      rename: { id, name in
        if name == "Refused" { throw NetworkError.unplayable("STATUS_FAILED") }
        await calls.record("rename:" + id + ":" + name)
      }, delete: { id in await calls.record("delete:" + id) })
    let app = AppModel(stateURL: URL(fileURLWithPath: "/tmp/account-manage-" + UUID().uuidString), accountPlaylistOperations: operations, sessionIsSignedIn: { true })
    await app.loadAccountPlaylists()
    XCTAssertNil(app.editableAccountPlaylist("VLown"))
    await app.resolvePlaylistOwnership("VLsaved")
    XCTAssertNil(app.editableAccountPlaylist("VLsaved"))
    do { try await app.renameAccountPlaylist("saved", title: "Forbidden"); XCTFail("Saved is not owned") } catch {}
    await app.resolvePlaylistOwnership("VLown")
    XCTAssertNotNil(app.editableAccountPlaylist("VLown"))
    let shelf = HomeShelf(title: "Playlists", items: [ShelfItem(id: "own", title: "Original", subtitle: "", browseId: "VLown")])
    app.home = .value([shelf]); app.library = .value([shelf])
    app.downloadCollections = [SavedDownloadCollection(id: "VLown", title: "Offline copy", subtitle: "", isPlaylist: true, videoIDs: ["offline-song"])]
    try await app.renameAccountPlaylist("VLown", title: "  Renamed  ")
    XCTAssertEqual(app.accountPlaylists.first?.title, "Renamed")
    if case .value(let shelves) = app.home { XCTAssertEqual(shelves.first?.items.first?.title, "Renamed") }
    do { try await app.renameAccountPlaylist("own", title: "Refused"); XCTFail("Server refused") } catch {}
    XCTAssertEqual(app.accountPlaylists.first?.title, "Renamed")
    do { try await app.deleteAccountPlaylist("saved"); XCTFail("Saved is not owned") } catch {}
    try await app.deleteAccountPlaylist("own")
    XCTAssertFalse(app.accountPlaylists.contains { $0.id == "own" })
    XCTAssertEqual(app.downloadCollections.first?.id, "VLown")
    if case .value(let shelves) = app.library { XCTAssertTrue(shelves.first?.items.isEmpty == true) }
    let events = await calls.values
    XCTAssertEqual(events, ["owner:VLsaved", "owner:VLown", "rename:own:Renamed", "delete:own"])
  }
  @MainActor
  func testAccountPlaylistsUseServerIDsKeepLocalHistoryAndRejectGuestWrites() async throws {
    let calls = AccountPlaylistCallLog()
    let operations = AccountPlaylistOperations(
      list: { [AccountPlaylist(id: "exact-playlist", title: "Account list", subtitle: "", thumbnailURL: nil)] },
      create: { name, songs in await calls.record("create:" + name + ":" + songs.map(\.id).joined(separator: ",")); return "VLnew-playlist" },
      add: { songs, id in await calls.record("add:" + id + ":" + songs.map(\.id).joined(separator: ",")) },
      ownership: { _ in false }, rename: { _, _ in }, delete: { _ in })
    let state = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: state) }
    let app = AppModel(stateURL: state, accountPlaylistOperations: operations, sessionIsSignedIn: { true })
    let legacy = UserPlaylist(id: UUID(), name: "Legacy local list", songs: [])
    app.playlists = [legacy]
    app.library = .value([])
    await app.loadAccountPlaylists()
    for id in ["first-recording", "second-recording", "third-recording"] {
      try await app.addToAccountPlaylist(Song(videoId: id, title: "Same title", artist: "Different artist"), id: "exact-playlist")
    }
    try await app.addToAccountPlaylist([
      Song(videoId: "album-one", title: "Same title", artist: "Artist"),
      Song(videoId: "album-other-version", title: "Same title", artist: "Artist")], id: "exact-playlist")
    do { try await app.addToAccountPlaylist([], id: "exact-playlist"); XCTFail("Empty batch") } catch {}
    do { try await app.addToAccountPlaylist([Song(videoId: "local:import", title: "Local", artist: "Local", localFile: "import.m4a")], id: "exact-playlist"); XCTFail("Local batch") } catch {}
    let created = try await app.createAccountPlaylist(named: "  New remote list  ", songs: [Song(videoId: "exact-recording", title: "Exact", artist: "Reference")])
    XCTAssertEqual(created.id, "new-playlist")
    XCTAssertEqual(created.title, "New remote list")
    XCTAssertEqual(app.playlists, [legacy])
    XCTAssertEqual(app.playlistOwnership["VLnew-playlist"], true)
    if case .value(let shelves) = app.library { XCTAssertEqual(shelves.first?.items.first?.browseId, "VLnew-playlist") } else { XCTFail("The library must retain its created playlist") }
    let before = await calls.values
    XCTAssertEqual(before, ["add:exact-playlist:first-recording", "add:exact-playlist:second-recording", "add:exact-playlist:third-recording", "add:exact-playlist:album-one,album-other-version", "create:New remote list:exact-recording"])
    let guest = AppModel(stateURL: state, accountPlaylistOperations: operations, sessionIsSignedIn: { false })
    do { _ = try await guest.createAccountPlaylist(named: "Guest", songs: []); XCTFail("Guest write") } catch {}
    do { try await guest.addToAccountPlaylist(Song(videoId: "guest", title: "Guest", artist: "Guest"), id: "exact-playlist"); XCTFail("Guest write") } catch {}
    do { try await guest.addToAccountPlaylist([Song(videoId: "guest", title: "Guest", artist: "Guest")], id: "exact-playlist"); XCTFail("Guest batch write") } catch {}
    let after = await calls.values
    XCTAssertEqual(after, before)
  }
  func testPlaylistEditsNormalizeBrowseIDsAndRejectServerRefusals() throws {
    for id in ["PLreference", "VLPLreference"] {
      let request = PlaylistEditRequest.body(id, actions: [["action": "ACTION_ADD_VIDEO", "addedVideoId": "exact-track"]])
      XCTAssertEqual(request["playlistId"] as? String, "PLreference")
      XCTAssertEqual((request["actions"] as? [[String: String]])?.first?["addedVideoId"], "exact-track")
    }
    XCTAssertNoThrow(try PlaylistEditRequest.validate(JSON(["status": "STATUS_SUCCEEDED"])))
    XCTAssertNoThrow(try PlaylistEditRequest.validate(JSON([:])))
    XCTAssertThrowsError(try PlaylistEditRequest.validate(JSON(["status": "STATUS_FAILED"])))
  }
  func testPlaylistOwnershipNeverUsesTrackMenusOrLibraryMembership() {
    let saveHeader: [String: Any] = ["buttons": [["toggleButtonRenderer": ["defaultIcon": ["iconType": "BOOKMARK_BORDER"]]]]]
    let other = JSON(["musicResponsiveHeaderRenderer": saveHeader,
      "tracks": [["menuNavigationItemRenderer": ["icon": ["iconType": "DELETE"]]]]])
    XCTAssertEqual(InnertubeParser.playlistOwned(other), false)
    XCTAssertEqual(InnertubeParser.playlistOwned(JSON(["musicEditablePlaylistDetailHeaderRenderer": [:]])), true)
    XCTAssertEqual(InnertubeParser.playlistOwned(JSON(["musicResponsiveHeaderRenderer": ["menu": ["menuNavigationItemRenderer": ["icon": ["iconType": "EDIT"]]]]])), true)
    XCTAssertNil(InnertubeParser.playlistOwned(JSON(["tracks": [["menuNavigationItemRenderer": ["icon": ["iconType": "DELETE"]]]]])))
    XCTAssertNil(InnertubeParser.playlistOwned(JSON([:])))
  }
  @MainActor
  func testPlaylistPinsPersistInOrderRefuseSixthAndKeepOldSettingsReadable() throws {
    let state = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: state) }
    let app = AppModel(stateURL: state)
    for index in 0..<5 { XCTAssertTrue(app.togglePinnedPlaylist("VL\(index)")) }
    let five = app.settings.pinnedPlaylists
    XCTAssertFalse(app.togglePinnedPlaylist("VL5"))
    XCTAssertEqual(app.settings.pinnedPlaylists, five)
    XCTAssertFalse(app.togglePinnedPlaylist("VL2"))
    XCTAssertTrue(app.togglePinnedPlaylist("VL5"))
    XCTAssertEqual(AppModel(stateURL: state).settings.pinnedPlaylists, ["VL0", "VL1", "VL3", "VL4", "VL5"])
    var legacy = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: state)) as? [String: Any])
    var settings = try XCTUnwrap(legacy["settings"] as? [String: Any])
    settings.removeValue(forKey: "pinnedPlaylists")
    legacy["settings"] = settings
    try JSONSerialization.data(withJSONObject: legacy).write(to: state)
    XCTAssertNil(AppModel(stateURL: state).settings.pinnedPlaylists)
  }
  func testPlaylistPinOrderKeepsUnpinnedRowsAndIgnoresMissingReleases() {
    let one = ShelfItem(id: "one", title: "One", subtitle: "", browseId: "VLone")
    let two = ShelfItem(id: "two", title: "Two", subtitle: "", browseId: "VLtwo")
    let track = ShelfItem(id: "track", title: "Track", subtitle: "", videoId: "track")
    let shelf = HomeShelf(title: "Playlists", items: [one, track, two])
    XCTAssertEqual(shelf.pinnedFirst(["VLtwo", "missing", "VLone"]).items, [two, one, track])
    XCTAssertEqual(shelf.pinnedFirst(["missing"]).items, shelf.items)
    let local = CollectionActionTarget(id: "local", title: "Local", subtitle: "", songs: [])
    XCTAssertNil(local.pinnableID)
    XCTAssertNil(local.remoteActionID)
  }
  func testNativeCollectionActionsUseBrowseIdentityAndKeepLocalGroupsLocal() {
    for (id, kind, title) in [("MPREalbum", BrowseKind.album, "Open album"),
      ("VLplaylist", .playlist, "Open playlist"), ("UCartist", .artist, "Open artist")] {
      let target = CollectionActionTarget(id: id, title: "Reference", subtitle: "", songs: [], browseID: id)
      XCTAssertEqual(target.actionKind, kind)
      XCTAssertEqual(target.openActionTitle, title)
      XCTAssertEqual(target.actionShareURL != nil, kind != .artist)
    }
    let local = CollectionActionTarget(id: "UCartist", title: "Local artist", subtitle: "", songs: [])
    XCTAssertEqual(local.actionKind, .other)
    XCTAssertNil(local.actionShareURL)
  }
  @MainActor
  func testNativeCollectionQueueLoadsEveryPageWithoutChangingTrackIdentity() async throws {
    let app = AppModel(stateURL: URL(fileURLWithPath: "/tmp/bp-context-" + UUID().uuidString))
    let first = Song(videoId: "original-one", title: "First", artist: "Reference")
    let second = Song(videoId: "original-two", title: "Second", artist: "Reference")
    let page = DetailPage(browseId: "MPREalbum", title: "Exact album", subtitle: "Reference",
      kind: .album, songs: [first], sections: [], continuation: "next")
    let target = CollectionActionTarget(id: page.browseId, title: page.title, subtitle: "",
      songs: [], page: page)
    let songs = try await app.songsForActionTarget(target) { token, source in
      XCTAssertEqual(token, "next")
      XCTAssertEqual(source.browseId, "MPREalbum")
      return ([first, second], nil)
    }
    XCTAssertEqual(songs.map(\.id), ["original-one", "original-two"])
    XCTAssertEqual(songs.map(\.albumName), ["Exact album", "Exact album"])
    do {
      _ = try await app.songsForActionTarget(target) { _, _ in throw URLError(.notConnectedToInternet) }
      XCTFail("An incomplete queue must report the page failure")
    } catch { XCTAssertEqual((error as? URLError)?.code, .notConnectedToInternet) }
    let local = CollectionActionTarget(id: "local", title: "Local", subtitle: "", songs: [second, first])
    let localSongs = try await app.songsForActionTarget(local)
    XCTAssertEqual(localSongs, [second, first])
  }
  @MainActor
  func testOfflineArtworkKeepsTrackAndCollectionCoversAndFallsBackFromHighResolution() async throws
  {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let png = try XCTUnwrap(
      UIGraphicsImageRenderer(size: CGSize(width: 24, height: 24)).image { context in
        UIColor.red.setFill()
        context.fill(CGRect(x: 0, y: 0, width: 24, height: 24))
      }.pngData())
    let original = try XCTUnwrap(
      URL(string: "https://lh3.googleusercontent.com/fixture=w120-h120-l90-rj"))
    XCTAssertNotEqual(original.artworkAt(1200), original)
    let cache = root.appendingPathComponent("Artwork")
    let cacheResult = await OfflineArtworkCache.copy(original, folder: cache) { source in
      guard source == original else { throw URLError(.badServerResponse) }
      return png
    }
    let cached = try XCTUnwrap(cacheResult)
    XCTAssertEqual(try Data(contentsOf: cached), png)
    let cacheHit = await OfflineArtworkCache.copy(original, folder: cache) { _ in
      throw URLError(.notConnectedToInternet)
    }
    XCTAssertEqual(cacheHit, cached)
    let invalid = await OfflineArtworkCache.copy(
      URL(string: "https://example.invalid/broken")!, folder: cache
    ) { _ in Data([0, 1, 2]) }
    XCTAssertNil(invalid)
    let audio = root.appendingPathComponent("audio.m4a")
    try Data([1, 2, 3]).write(to: audio)
    let app = AppModel(
      stateURL: root.appendingPathComponent("state.json"),
      cacheArtwork: { url in await OfflineArtworkCache.copy(url, folder: cache) { _ in png } },
      downloadAudio: { _, _ in audio })
    defer { for record in app.downloads { app.removeDownload(record) } }
    let song = Song(
      videoId: "offline-cover", title: "Offline", artist: "Test", thumbnailURL: original)
    let page = DetailPage(
      browseId: "VLoffline-cover", title: "Offline playlist", subtitle: "Test",
      thumbnailURL: URL(string: "https://example.invalid/playlist-cover"), kind: .playlist,
      songs: [song], sections: [])
    try await app.downloadAll(page)
    for _ in 0..<100 {
      if app.downloadStates[song.id] == .complete
        && app.downloadCollections.first?.thumbnailURL?.isFileURL == true
      {
        break
      }
      try await Task.sleep(for: .milliseconds(10))
    }
    XCTAssertEqual(app.downloadStates[song.id], .complete)
    let record = try XCTUnwrap(app.downloads.first)
    let collectionCover = try XCTUnwrap(app.downloadCollections.first?.thumbnailURL)
    XCTAssertEqual(record.song.thumbnailURL, cached)
    XCTAssertTrue(collectionCover.isFileURL)
    XCTAssertNotEqual(collectionCover, cached)
    XCTAssertNotNil(UIImage(data: try Data(contentsOf: collectionCover)))
    let restored = AppModel(stateURL: root.appendingPathComponent("state.json"))
    XCTAssertEqual(restored.downloads.first?.song.thumbnailURL, cached)
    XCTAssertEqual(restored.downloadCollections.first?.thumbnailURL, collectionCover)
  }
  func testLocalSortsMatchAndroidAndOldLibrariesStillDecode() throws {
    let alpha = Song(
      videoId: "alpha", title: "Alpha", artist: "Artist",
      localDateAddedSeconds: 10, localDateModifiedSeconds: 30)
    let zulu = Song(
      videoId: "zulu", title: "zulu", artist: "Artist",
      localDateAddedSeconds: 20, localDateModifiedSeconds: 10)
    let beta = Song(videoId: "beta", title: "Beta", artist: "Artist")
    let songs = [zulu, alpha, beta]
    XCTAssertEqual(
      LocalMusicSort.titleAscending.ordered(songs).map(\.id), ["alpha", "beta", "zulu"])
    XCTAssertEqual(
      LocalMusicSort.titleDescending.ordered(songs).map(\.id), ["zulu", "beta", "alpha"])
    XCTAssertEqual(LocalMusicSort.dateAdded.ordered(songs).map(\.id), ["zulu", "alpha", "beta"])
    XCTAssertEqual(LocalMusicSort.dateModified.ordered(songs).map(\.id), ["alpha", "zulu", "beta"])
    var older = try XCTUnwrap(
      JSONSerialization.jsonObject(with: JSONEncoder().encode(alpha)) as? [String: Any])
    older.removeValue(forKey: "localDateAddedSeconds")
    older.removeValue(forKey: "localDateModifiedSeconds")
    let decoded = try JSONDecoder().decode(
      Song.self, from: JSONSerialization.data(withJSONObject: older))
    XCTAssertNil(decoded.localDateAddedSeconds)
    XCTAssertEqual(decoded.title, alpha.title)
    var settings = Settings()
    settings.localMusicSort = .dateAdded
    settings.localMusicGrid = true
    settings.downloadedMusicSort = .dateModified
    settings.downloadedMusicGrid = false
    let roundTrip = try JSONDecoder().decode(Settings.self, from: JSONEncoder().encode(settings))
    XCTAssertEqual(roundTrip.localMusicSort, .dateAdded)
    XCTAssertEqual(roundTrip.localMusicGrid, true)
    XCTAssertEqual(roundTrip.downloadedMusicSort, .dateModified)
    XCTAssertEqual(roundTrip.downloadedMusicGrid, false)
    var oldSettings = try XCTUnwrap(
      JSONSerialization.jsonObject(with: JSONEncoder().encode(settings)) as? [String: Any])
    oldSettings.removeValue(forKey: "localMusicSort")
    oldSettings.removeValue(forKey: "localMusicGrid")
    oldSettings.removeValue(forKey: "downloadedMusicSort")
    oldSettings.removeValue(forKey: "downloadedMusicGrid")
    let defaultSettings = try JSONDecoder().decode(
      Settings.self, from: JSONSerialization.data(withJSONObject: oldSettings))
    XCTAssertEqual(defaultSettings.localMusicSort ?? .titleAscending, .titleAscending)
    XCTAssertFalse(defaultSettings.localMusicGrid ?? false)
    XCTAssertEqual(defaultSettings.downloadedMusicSort ?? .titleAscending, .titleAscending)
    XCTAssertFalse(defaultSettings.downloadedMusicGrid ?? false)
    let record = DownloadRecord(
      song: beta, fileName: "beta.m4a", downloadedAt: Date(timeIntervalSince1970: 99))
    XCTAssertEqual(record.offlineSong.localDateAddedSeconds, 99)
    XCTAssertEqual(record.offlineSong.localDateModifiedSeconds, 99)
    XCTAssertEqual(record.offlineSong.localFile, "Downloads/beta.m4a")
  }
  func testLocalImportsReadArtistAlbumTitleAndDurationFromAudioTags() async throws {
    let source = try XCTUnwrap(
      Bundle(for: Self.self).url(
        forResource: "tagged", withExtension: "m4a",
        subdirectory: "Fixtures/LocalAudio"))
    let song = await LocalAudioTags.song(
      at: source, localFile: "saved.m4a", fallbackTitle: "Filename")
    XCTAssertEqual(song.title, "Tagged local song")
    XCTAssertEqual(song.artist, "Local fixture artist")
    XCTAssertEqual(song.albumName, "Local fixture album")
    XCTAssertEqual(song.durationText, "0:01")
    XCTAssertEqual(song.localFile, "saved.m4a")
    XCTAssertTrue(song.isLocal)
    let covered = try XCTUnwrap(
      Bundle(for: Self.self).url(
        forResource: "tagged-cover", withExtension: "m4a",
        subdirectory: "Fixtures/LocalAudio"))
    let artworkSong = await LocalAudioTags.song(
      at: covered, localFile: "covered.m4a", fallbackTitle: "Filename")
    let artwork = try XCTUnwrap(artworkSong.thumbnailURL)
    defer { try? FileManager.default.removeItem(at: artwork) }
    XCTAssertTrue(artwork.isFileURL)
    let data = try await ArtworkData.load(artwork)
    XCTAssertNotNil(UIImage(data: data))
    let relocated = URL(
      fileURLWithPath: "/old-container/Documents/LocalArtwork/" + artwork.lastPathComponent)
    XCTAssertEqual(relocated.artworkAt(480), artwork)
    let restoredData = try await ArtworkData.load(relocated)
    XCTAssertEqual(restoredData, data)
    let missing = await LocalAudioTags.song(
      at: source.deletingLastPathComponent().appendingPathComponent("missing.m4a"),
      localFile: "missing.m4a", fallbackTitle: "Filename")
    XCTAssertEqual(missing.title, "Filename")
    XCTAssertEqual(missing.artist, "Unknown Artist")
    XCTAssertNil(missing.albumName)
    XCTAssertNil(missing.durationText)
  }
  @MainActor
  func testDownloadedCollectionsKeepTheirIdentityOrderAndAlbumTags() async throws {
    let state = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: state) }
    let app = AppModel(
      stateURL: state, downloadAudio: { _, _ in throw URLError(.cannotConnectToHost) })
    let songs = (0..<3).map {
      Song(videoId: "collection-\($0)", title: "Track \($0)", artist: "Test")
    }
    var page = DetailPage(
      browseId: "VLsaved", title: "Same title", subtitle: "Playlist credit", kind: .playlist,
      songs: [songs[1], songs[0]], sections: [], continuation: "next")
    try await app.downloadAll(page) { _, _ in ([songs[0], songs[2]], nil) }
    XCTAssertEqual(
      app.downloadCollections.first?.videoIDs, [songs[1].id, songs[0].id, songs[2].id])
    XCTAssertNil(app.downloadSongs[songs[0].id]?.albumName)
    XCTAssertNil(app.downloadSongs[songs[0].id]?.albumBrowseId)
    page.songs = [songs[2], songs[1]]
    page.continuation = nil
    try await app.downloadAll(page)
    XCTAssertEqual(app.downloadCollections.count, 1)
    XCTAssertEqual(
      app.downloadCollections.first?.videoIDs, [songs[2].id, songs[1].id])
    XCTAssertEqual(app.downloadCollections.first?.catalogueComplete, true)
    app.downloads = [songs[0], songs[2]].map {
      DownloadRecord(song: $0, fileName: $0.id + ".m4a", downloadedAt: .now)
    }
    app.save()
    let restored = AppModel(stateURL: state)
    let record = try XCTUnwrap(restored.downloadCollections.first)
    XCTAssertTrue(record.isPlaylist)
    XCTAssertEqual(
      record.availableSongs(in: restored.downloads).map(\.id), [songs[2].id])
    let albumSong = Song(videoId: "collection-album", title: "Album track", artist: "Test")
    let album = DetailPage(
      browseId: "MPREother", title: "Same title", subtitle: "Album credit", kind: .album,
      songs: [albumSong], sections: [])
    try await app.downloadAll(album)
    XCTAssertEqual(app.downloadCollections.count, 2)
    XCTAssertEqual(app.downloadSongs[albumSong.id]?.albumName, "Same title")
    XCTAssertEqual(app.downloadSongs[albumSong.id]?.albumBrowseId, album.browseId)
  }
  @MainActor
  func testDownloadAllFollowsPagesDeduplicatesAndRejectsRepeatedTokens() async throws {
    let state = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let app = AppModel(
      stateURL: state, downloadAudio: { _, _ in throw URLError(.cannotConnectToHost) })
    let songs = (0..<3).map { Song(videoId: "paged-\($0)", title: "Track \($0)", artist: "Test") }
    let page = DetailPage(
      browseId: "VLpaged", title: "Playlist", subtitle: "", kind: .playlist,
      songs: [songs[0]], sections: [], continuation: "next")
    try await app.downloadAll(page) { token, _ in
      token == "next" ? ([songs[0], songs[1]], "last") : ([songs[1], songs[2]], nil)
    }
    XCTAssertEqual(Set(app.downloadSongs.keys), Set(songs.map(\.id)))
    XCTAssertEqual(app.downloadCollections.first?.catalogueComplete, true)
    let entireQueue = try await app.songsForCollection(page) { token, _ in
      token == "next" ? ([songs[0], songs[1]], "last") : ([songs[1], songs[2]], nil)
    }
    XCTAssertEqual(entireQueue.map(\.id), songs.map(\.id))
    do {
      _ = try await app.songsForCollection(page) { _, _ in ([songs[0]], "next") }
      XCTFail("A looping collection must not enqueue a silently truncated playlist")
    } catch { XCTAssertTrue(error.localizedDescription.contains("rest of this list")) }
    do {
      try await app.downloadAll(page) { _, _ in ([songs[0]], "next") }
      XCTFail("A looping continuation must not silently report the whole list as downloaded")
    } catch {
      XCTAssertTrue(error.localizedDescription.contains("rest of this list"))
    }
    XCTAssertEqual(app.downloadCollections.first?.catalogueComplete, false)
  }
  @MainActor
  func testAlbumDownloadsUseFourWorkersAndSkipCancelledQueuedTracks() async throws {
    let probe = BatchDownloadProbe()
    let state = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let app = AppModel(
      stateURL: state,
      downloadAudio: { song, _ in
        await probe.begin(song.id)
        do { try await Task.sleep(for: .milliseconds(120)) } catch {
          await probe.end()
          throw error
        }
        await probe.end()
        throw URLError(.cannotConnectToHost)
      })
    let songs = (0..<9).map { Song(videoId: "batch-\($0)", title: "Track \($0)", artist: "Test") }
    for song in songs { app.download(song) }
    app.download(songs[0])
    app.cancelDownload(songs[7].id)
    XCTAssertEqual(app.downloadStates[songs[8].id], .queued)
    for _ in 0..<150 {
      let snapshot = await probe.snapshot()
      let allFinished = songs.filter { $0.id != songs[7].id }.allSatisfy {
        if case .failed = app.downloadStates[$0.id] { return true }
        return false
      }
      if snapshot.started.count == 8 && snapshot.active == 0 && allFinished { break }
      try await Task.sleep(for: .milliseconds(10))
    }
    let snapshot = await probe.snapshot()
    XCTAssertEqual(snapshot.peak, 4)
    XCTAssertEqual(snapshot.started.count, 8)
    XCTAssertEqual(
      Set(snapshot.started), Set(songs.enumerated().filter { $0.offset != 7 }.map { $0.element.id })
    )
    XCTAssertEqual(Set(snapshot.started.prefix(4)), Set(songs.prefix(4).map(\.id)))
    XCTAssertEqual(snapshot.active, 0)
    XCTAssertEqual(app.downloadStates[songs[7].id], .cancelled)
    for song in songs where song.id != songs[7].id {
      guard case .failed = app.downloadStates[song.id] else {
        return XCTFail("A failed worker must release its slot for the next queued track")
      }
    }
  }
  @MainActor
  func testAlbumArtworkLooksUpTheSameReleaseWhenConnectionReturns() async throws {
    let clip = try XCTUnwrap(Bundle(for: Self.self).url(
      forResource: "loop-test", withExtension: "mp4", subdirectory: "Fixtures/Canvas"))
    let loader = ControlledCanvasLookup()
    let state = FileManager.default.temporaryDirectory.appendingPathComponent("album-canvas-\(UUID()).json")
    let app = AppModel(stateURL: state, scrobblePreferences: nil)
    app.settings.animatedCanvas = true
    app.settings.canvasOverCellular = true
    let player = PlayerModel(scrobblePreferences: nil, hapticsPreferences: nil, soundPreferences: nil)
    let song = Song(videoId: "album-canvas-recording", title: "Machine", artist: "colby!")
    let page = DetailPage(browseId: "album-canvas-release", title: "Machine", subtitle: "colby!",
      thumbnailURL: nil, kind: .album, songs: [song], sections: [], description: nil)
    func view(connected: Bool) -> some View {
      ReleaseDetailView(page: page, networkAvailable: { connected },
        loadCanvas: { await loader.load($0.id) }).environment(app).environment(player)
    }
    let previous = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
      .flatMap(\.windows).first(where: \.isKeyWindow)
    let host = UIHostingController(rootView: view(connected: false))
    let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 820, height: 1180))
    window.rootViewController = host
    window.makeKeyAndVisible()
    defer {
      window.isHidden = true
      previous?.makeKeyAndVisible()
      try? FileManager.default.removeItem(at: state)
      Task { await loader.finishAll() }
    }
    try await Task.sleep(for: .milliseconds(150))
    let offlineRequest = await loader.hasRequest(song.id)
    XCTAssertFalse(offlineRequest)
    host.rootView = view(connected: true)
    for _ in 0..<100 {
      if await loader.hasRequest(song.id) { break }
      try await Task.sleep(for: .milliseconds(10))
    }
    let restoredRequest = await loader.hasRequest(song.id)
    XCTAssertTrue(restoredRequest)
    await loader.finish(song.id, result: CanvasArtwork(url: clip, title: song.title,
      artist: song.artist, album: "Machine - Single"))
    try await Task.sleep(for: .milliseconds(150))
    host.rootView = view(connected: false)
    try await Task.sleep(for: .milliseconds(150))
    host.rootView = view(connected: true)
    try await Task.sleep(for: .milliseconds(150))
    let duplicateRequest = await loader.hasRequest(song.id)
    XCTAssertFalse(duplicateRequest)
  }

  @MainActor
  func testCanvasRequestsFollowAnimationAndCellularSettingsAcrossChanges() async throws {
    let clip = try XCTUnwrap(Bundle(for: Self.self).url(
      forResource: "loop-test", withExtension: "mp4", subdirectory: "Fixtures/Canvas"))
    let loader = ControlledCanvasLookup()
    let state = FileManager.default.temporaryDirectory.appendingPathComponent("canvas-policy-\(UUID()).json")
    let app = AppModel(stateURL: state, scrobblePreferences: nil)
    app.settings.animatedCanvas = false
    app.settings.canvasOverCellular = false
    let song = Song(videoId: "policy-canvas", title: "Song", artist: "Artist")
    var resolved: [URL?] = []
    func artwork(metered: Bool) -> some View {
      DynamicArtwork(song: song, size: 96, radius: 8,
        networkMetered: { metered }, loadCanvas: { await loader.load($0.videoId) },
        onCanvasResolved: { resolved.append($0?.url) }).environment(app)
    }
    let previous = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
      .flatMap(\.windows).first(where: \.isKeyWindow)
    let host = UIHostingController(rootView: artwork(metered: false))
    let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 96, height: 96))
    window.rootViewController = host; window.makeKeyAndVisible()
    defer {
      window.isHidden = true; previous?.makeKeyAndVisible()
      try? FileManager.default.removeItem(at: state)
      Task { await loader.finishAll() }
    }
    func waitForRequest() async throws {
      for _ in 0..<100 {
        if await loader.hasRequest(song.id) { return }
        try await Task.sleep(for: .milliseconds(10))
      }
      XCTFail("An allowed canvas must start loading without changing songs")
    }
    try await Task.sleep(for: .milliseconds(120))
    let disabledRequest = await loader.hasRequest(song.id)
    XCTAssertFalse(disabledRequest)
    app.settings.animatedCanvas = true
    try await waitForRequest()
    await loader.finish(song.id, result: CanvasArtwork(url: clip))
    for _ in 0..<100 {
      if resolved.last == clip { break }
      try await Task.sleep(for: .milliseconds(10))
    }
    XCTAssertEqual(resolved.last, clip)
    host.rootView = artwork(metered: true)
    try await Task.sleep(for: .milliseconds(120))
    XCTAssertNil(resolved.last ?? nil)
    let cellularRequest = await loader.hasRequest(song.id)
    XCTAssertFalse(cellularRequest)
    app.settings.canvasOverCellular = true
    try await waitForRequest()
    app.settings.canvasOverCellular = false
    try await Task.sleep(for: .milliseconds(100))
    await loader.finish(song.id, result: CanvasArtwork(url: clip))
    try await Task.sleep(for: .milliseconds(100))
    XCTAssertNil(resolved.last ?? nil, "A cancelled cellular request must not restore a disabled canvas")
    host.rootView = artwork(metered: false)
    try await waitForRequest()
    await loader.finish(song.id, result: CanvasArtwork(url: clip))
    for _ in 0..<100 {
      if resolved.last == clip { break }
      try await Task.sleep(for: .milliseconds(10))
    }
    XCTAssertEqual(resolved.last, clip)
  }

  @MainActor
  func testChangingSongsKeepsSharedAlbumCanvasWhenLookupIsEmpty() async throws {
    let clip = try XCTUnwrap(Bundle(for: Self.self).url(
      forResource: "loop-test", withExtension: "mp4", subdirectory: "Fixtures/Canvas"))
    let loader = ControlledCanvasLookup()
    let app = AppModel()
    let saved = app.settings
    app.settings.animatedCanvas = true
    let first = Song(videoId: "first", title: "First", artist: "Artist", albumName: "Album", albumBrowseId: "release")
    let next = Song(videoId: "next", title: "Next", artist: "Guest", albumName: "Album", albumBrowseId: "release")
    let other = Song(videoId: "other", title: "Other", artist: "Artist", albumName: "Album", albumBrowseId: "other-release")
    let legacy = (1...3).map { Song(videoId: "legacy-\($0)", title: "Legacy \($0)", artist: "Artist") }
    let records = legacy.map { DownloadRecord(song: $0, fileName: $0.id + ".m4a", downloadedAt: .now) }
    let album = SavedDownloadCollection(id: "release", title: "Album", subtitle: "Artist", isPlaylist: false,
      videoIDs: legacy.map(\.id))
    let playlist = SavedDownloadCollection(id: "playlist", title: "Mix", subtitle: "", isPlaylist: true,
      videoIDs: legacy.map(\.id))
    let snapshot = DownloadedMusicSnapshot(records: records, saved: [album, playlist])
    let downloaded = try XCTUnwrap(snapshot.albums.first).songs
    XCTAssertEqual(downloaded.map(\.albumBrowseId), ["release", "release", "release"])
    XCTAssertEqual(downloaded.map(\.albumName), ["Album", "Album", "Album"])
    XCTAssertEqual(album.availableSongs(in: records), downloaded)
    XCTAssertTrue(snapshot.playlists.first?.songs.allSatisfy { $0.albumBrowseId == nil } == true)
    let canvas = CanvasArtwork(url: clip, title: first.title, artist: first.artist, album: first.albumName,
      isAlbumArtwork: true)
    var resolved: [CanvasArtwork?] = []
    var rendered: [Bool] = []
    func artwork(_ song: Song, width: CGFloat = 96) -> some View {
      DynamicArtwork(song: song, size: width, radius: 8, onRenderedChanged: { rendered.append($0) },
        networkMetered: { false }, networkAvailable: { true }, loadCanvas: { await loader.load($0.id) },
        onCanvasResolved: { resolved.append($0) }).environment(app)
    }
    let previous = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
      .flatMap(\.windows).first(where: \.isKeyWindow)
    let host = UIHostingController(rootView: artwork(first))
    let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 96, height: 96))
    window.rootViewController = host
    window.makeKeyAndVisible()
    defer {
      app.settings = saved
      window.isHidden = true
      previous?.makeKeyAndVisible()
      Task { await loader.finishAll() }
    }
    func waitForRequest(_ song: Song) async throws {
      for _ in 0..<100 {
        if await loader.hasRequest(song.id) { return }
        try await Task.sleep(for: .milliseconds(10))
      }
      XCTFail("No artwork request for \(song.id)")
    }
    try await waitForRequest(first)
    await loader.finish(first.id, result: canvas)
    for _ in 0..<100 {
      if rendered.last == true { break }
      try await Task.sleep(for: .milliseconds(20))
    }
    XCTAssertEqual(resolved.last ?? nil, canvas)
    XCTAssertEqual(rendered.last, true)
    rendered.removeAll()
    host.rootView = artwork(next)
    try await waitForRequest(next)
    XCTAssertEqual(resolved.last ?? nil, canvas)
    await loader.finish(next.id, result: nil)
    try await Task.sleep(for: .milliseconds(120))
    XCTAssertEqual(resolved.last ?? nil, canvas)
    XCTAssertFalse(rendered.contains(false))
    for (index, width) in [CGFloat(96), 180].enumerated() {
      let ordered = index == 0 ? downloaded : Array(downloaded.reversed())
      for song in ordered + [next] + ordered {
        host.rootView = artwork(song, width: width)
        try await Task.sleep(for: .milliseconds(35))
      }
      XCTAssertEqual(resolved.last ?? nil, canvas)
      XCTAssertFalse(rendered.contains(false))
    }
    host.rootView = artwork(other, width: 180)
    try await waitForRequest(other)
    await loader.finish(other.id, result: nil)
    XCTAssertNil(resolved.last ?? nil)
    XCTAssertEqual(rendered.last, false)
    XCTAssertFalse(CanvasArtwork(url: clip).canCarry(from: first, to: next))
  }

  @MainActor
  func testCancelledArtworkLookupCannotEraseTheFollowingSongsCanvas() async throws {
    let source = try XCTUnwrap(
      Bundle(for: Self.self).url(
        forResource: "loop-test", withExtension: "mp4", subdirectory: "Fixtures/Canvas"))
    let loader = ControlledCanvasLookup()
    let app = AppModel()
    let saved = app.settings
    app.settings.animatedCanvas = true
    let old = Song(videoId: "old-canvas", title: "Old", artist: "Artist")
    let next = Song(videoId: "new-canvas", title: "Next", artist: "Artist")
    var resolvedURLs: [URL?] = []
    func artwork(_ song: Song) -> some View {
      DynamicArtwork(
        song: song, size: 96, radius: 8,
        loadCanvas: { await loader.load($0.videoId) },
        onCanvasResolved: { resolvedURLs.append($0?.url) }
      ).environment(app)
    }
    let previousWindow = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
      .flatMap(\.windows).first(where: \.isKeyWindow)
    let host = UIHostingController(rootView: artwork(old))
    let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 96, height: 96))
    window.rootViewController = host
    window.makeKeyAndVisible()
    defer {
      app.settings = saved
      window.isHidden = true
      previousWindow?.makeKeyAndVisible()
      Task { await loader.finishAll() }
    }
    for _ in 0..<100 {
      if await loader.hasRequest(old.videoId) { break }
      try await Task.sleep(for: .milliseconds(10))
    }
    let oldRequested = await loader.hasRequest(old.videoId)
    XCTAssertTrue(oldRequested)
    host.rootView = artwork(next)
    for _ in 0..<100 {
      if await loader.hasRequest(next.videoId) { break }
      try await Task.sleep(for: .milliseconds(10))
    }
    await loader.finish(next.videoId, result: CanvasArtwork(url: source))
    for _ in 0..<100 {
      if resolvedURLs.last == source { break }
      try await Task.sleep(for: .milliseconds(10))
    }
    XCTAssertEqual(resolvedURLs.last, source)
    await loader.finish(old.videoId, result: nil)
    try await Task.sleep(for: .milliseconds(120))
    XCTAssertEqual(
      resolvedURLs.last, source,
      "A late cancelled result must not remove the next track's selected artwork")
  }

  func testExplicitPreferenceKeepsTheArtistRecordingAndRelease() throws {
    let clean = Song(
      videoId: "clean", title: "God's Plan", artist: "Drake",
      durationText: "3:19", albumName: "Scorpion", isExplicit: false)
    var explicit = clean
    explicit = Song(
      videoId: "explicit", title: clean.title, artist: clean.artist,
      durationText: "3:19", albumName: clean.albumName, isExplicit: true)
    let cover = Song(
      videoId: "cover", title: clean.title, artist: "Another artist",
      durationText: "3:19", albumName: clean.albumName, isExplicit: true)
    let remix = Song(
      videoId: "remix", title: "God's Plan (Remix)", artist: "Drake",
      durationText: "3:19", albumName: clean.albumName, isExplicit: true)
    let differentRelease = Song(
      videoId: "release", title: clean.title, artist: "Drake",
      durationText: "3:19", albumName: "Other release", isExplicit: true)
    XCTAssertEqual(
      ExplicitEditionPolicy.preferred(clean, among: [cover, remix, differentRelease]), clean)
    XCTAssertEqual(ExplicitEditionPolicy.preferred(clean, among: [cover, explicit]), explicit)
    XCTAssertEqual(ExplicitEditionPolicy.preferred(explicit, among: [clean]), explicit)
    let ordered = ExplicitEditionPolicy.order([.topSong(clean), .song(cover), .song(explicit)])
    XCTAssertEqual(ordered.compactMap(\.track).map(\.videoId), ["explicit", "cover", "clean"])
    guard case .topSong = ordered[0] else {
      return XCTFail("The result card must retain its layout role")
    }
    var unknownDuration = clean
    unknownDuration.durationText = nil
    XCTAssertEqual(
      ExplicitEditionPolicy.preferred(unknownDuration, among: [explicit]), unknownDuration)

    let encoder = JSONEncoder()
    var object = try XCTUnwrap(
      JSONSerialization.jsonObject(with: encoder.encode(clean)) as? [String: Any])
    object.removeValue(forKey: "isExplicit")
    XCTAssertNil(
      try JSONDecoder().decode(Song.self, from: JSONSerialization.data(withJSONObject: object))
        .isExplicit)
  }

  func testExplicitPreferenceAppliesAcrossArtistsAndTitles() {
    for (title, artist, album, duration) in [
      ("Starboy", "The Weeknd", "Starboy", "3:50"),
      ("Cry For Me", "The Weeknd", "Hurry Up Tomorrow", "3:44"),
      ("NEMESIS", "Booba", "NEMESIS", "2:14"),
      ("Intrusive Thoughts", "Natalie Jane", "Where Am I?", "3:22"),
    ] {
      let clean = Song(
        videoId: "clean-\(title)", title: title, artist: artist,
        durationText: duration, albumName: album)
      let explicit = Song(
        videoId: "explicit-\(title)", title: title, artist: artist,
        durationText: duration, albumName: album, isExplicit: true)
      XCTAssertEqual(
        ExplicitEditionPolicy.preferred(clean, among: [explicit]).videoId, explicit.videoId)
      XCTAssertEqual(
        ExplicitEditionPolicy.order([.song(clean), .song(explicit)]).first?.track?.videoId,
        explicit.videoId)
    }
  }

  @MainActor
  func testCanvasKeepsPlayingItsFallbackThroughRepeatedViewUpdates() async throws {
    let clip = try XCTUnwrap(Bundle(for: Self.self).url(
      forResource: "loop-test", withExtension: "mp4", subdirectory: "Fixtures/Canvas"))
    let missing = clip.deletingLastPathComponent().appendingPathComponent("missing.mp4")
    let state = FileManager.default.temporaryDirectory.appendingPathComponent("canvas-bulk-\(UUID()).json")
    let app = AppModel(stateURL: state, scrobblePreferences: nil,
      downloadLyrics: { _ in }, downloadAudio: { _, progress in
        for step in 1...60 {
          try await Task.sleep(for: .milliseconds(200))
          progress(Double(step) / 60)
        }
        throw CancellationError()
      })
    for index in 0..<8 {
      app.addToMusicLibrary(Song(videoId: "canvas-bulk-\(index)", title: "Track \(index)", artist: "Artist"))
    }
    XCTAssertTrue(app.libraryDownload.start(app: app, useSystemTask: false))
    let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 96, height: 128))
    let previous = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
      .flatMap(\.windows).first(where: \.isKeyWindow)
    window.rootViewController = UIViewController()
    let canvas = LoopView(url: missing, isPlaying: true)
    canvas.fallbackURL = clip
    canvas.frame = window.bounds
    window.rootViewController?.view.addSubview(canvas)
    window.makeKeyAndVisible()
    defer {
      app.libraryDownload.cancel()
      try? FileManager.default.removeItem(at: state)
      canvas.releaseResources()
      window.isHidden = true
      previous?.makeKey()
    }
    let player = try XCTUnwrap(
      (canvas.layer.sublayers?.first as? AVPlayerLayer)?.player)
    let deadline = ContinuousClock.now.advanced(by: .seconds(8))
    while player.currentItem?.status != .readyToPlay && ContinuousClock.now < deadline {
      canvas.load(missing)
      canvas.setPlayback(true)
      try await Task.sleep(for: .milliseconds(30))
    }
    XCTAssertEqual(player.currentItem?.status, .readyToPlay)
    XCTAssertTrue(app.libraryDownload.active)
    let start = player.currentTime().seconds
    for _ in 0..<16 {
      canvas.load(missing)
      canvas.setPlayback(true)
      try await Task.sleep(for: .milliseconds(30))
    }
    XCTAssertGreaterThan(player.currentTime().seconds, start + 0.1)
  }

  @MainActor
  func testCanvasTemporaryLayerReadinessLossDoesNotReturnToStillArtwork() async throws {
    let clip = try XCTUnwrap(Bundle(for: Self.self).url(
      forResource: "loop-test", withExtension: "mp4", subdirectory: "Fixtures/Canvas"))
    let replacement = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".mp4")
    try FileManager.default.copyItem(at: clip, to: replacement)
    let previous = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
      .flatMap(\.windows).first(where: \.isKeyWindow)
    let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 96, height: 128))
    window.rootViewController = UIViewController()
    let canvas = LoopView(url: clip, isPlaying: true)
    var states: [Bool] = []
    canvas.onRenderedChanged = { states.append($0) }
    canvas.frame = window.bounds
    window.rootViewController?.view.addSubview(canvas)
    window.makeKeyAndVisible()
    defer {
      canvas.releaseResources()
      window.isHidden = true
      previous?.makeKey()
      try? FileManager.default.removeItem(at: replacement)
    }
    let layer = try XCTUnwrap(canvas.layer.sublayers?.first { $0 is AVPlayerLayer } as? AVPlayerLayer)
    let player = try XCTUnwrap(layer.player)
    for _ in 0..<100 where !states.contains(true) { try await Task.sleep(for: .milliseconds(50)) }
    let rendered = try XCTUnwrap(states.firstIndex(of: true))
    layer.player = nil
    for _ in 0..<40 where layer.isReadyForDisplay { try await Task.sleep(for: .milliseconds(25)) }
    XCTAssertFalse(layer.isReadyForDisplay)
    try await Task.sleep(for: .milliseconds(100))
    XCTAssertTrue(states[rendered...].allSatisfy { $0 }, "A temporary display-layer reset must not collapse the animated artwork")
    layer.player = player
    for _ in 0..<100 where !layer.isReadyForDisplay { try await Task.sleep(for: .milliseconds(25)) }
    XCTAssertTrue(layer.isReadyForDisplay)
    canvas.load(replacement)
    XCTAssertEqual(states.last, false, "Changing the recording must still reset its first-frame readiness")
    for _ in 0..<100 where states.last != true { try await Task.sleep(for: .milliseconds(25)) }
    XCTAssertEqual(states.last, true)
  }

  @MainActor
  func testCanvasPauseAndResumeRetainsTheLoadedClipAndPlaybackPosition() async throws {
    let url = try XCTUnwrap(
      Bundle(for: Self.self).url(
        forResource: "loop-test", withExtension: "mp4", subdirectory: "Fixtures/Canvas"))
    let previousWindow = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
      .flatMap(\.windows).first(where: \.isKeyWindow)
    let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 96, height: 128))
    window.rootViewController = UIViewController()
    let canvas = LoopView(url: url, isPlaying: false)
    canvas.frame = window.bounds
    window.rootViewController?.view.addSubview(canvas)
    window.makeKeyAndVisible()
    defer {
      window.isHidden = true
      previousWindow?.makeKey()
    }
    let player = try XCTUnwrap(
      (canvas.layer.sublayers?.first { $0 is AVPlayerLayer } as? AVPlayerLayer)?.player)
    let deadline = ContinuousClock.now.advanced(by: .seconds(5))
    while player.currentItem?.status != .readyToPlay && ContinuousClock.now < deadline {
      try await Task.sleep(for: .milliseconds(50))
    }
    XCTAssertEqual(player.currentItem?.status, .readyToPlay)
    await player.seek(
      to: CMTime(seconds: 2, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero
    )
    let originalItem = try XCTUnwrap(player.currentItem)
    let pausedAt = player.currentTime().seconds
    canvas.load(url)
    canvas.setPlayback(false)
    try await Task.sleep(for: .milliseconds(200))
    XCTAssertTrue(player.currentItem === originalItem)
    XCTAssertEqual(player.currentTime().seconds, pausedAt, accuracy: 0.05)
    canvas.setPlayback(true)
    try await Task.sleep(for: .milliseconds(400))
    XCTAssertTrue(player.currentItem === originalItem)
    XCTAssertGreaterThan(player.currentTime().seconds, pausedAt + 0.1)
    canvas.setPlayback(false)
  }

  func testLyricsRecordingRejectsRemixCoverAndWrongDuration() {
    let song = Song(
      videoId: "original", title: "Blinding Lights", artist: "The Weeknd", durationText: "3:22")
    XCTAssertTrue(
      LyricsRepository.recordingMatches(
        ["track_name": "Blinding Lights", "artist_name": "The Weeknd", "duration": 202], song: song)
    )
    XCTAssertFalse(
      LyricsRepository.recordingMatches(
        [
          "track_name": "Blinding Lights (Remix)", "artist_name": "The Weeknd, ROSALÍA",
          "duration": 216,
        ], song: song))
    XCTAssertFalse(
      LyricsRepository.recordingMatches(
        ["track_name": "Blinding Lights", "artist_name": "Revelries", "duration": 202], song: song))
    XCTAssertFalse(
      LyricsRepository.recordingMatches(
        ["track_name": "Blinding Lights", "artist_name": "The Weeknd", "duration": 250], song: song)
    )
  }
  @MainActor
  func testSeekingAndReselectingCurrentSongNeverAdvancesToNextRecording() async throws {
    let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    let url = documents.appendingPathComponent("identity-" + UUID().uuidString + ".caf")
    let format = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 2)!
    let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 44100 * 20)!
    buffer.frameLength = buffer.frameCapacity
    let file = try AVAudioFile(forWriting: url, settings: format.settings)
    try file.write(from: buffer)
    let player = PlayerModel()
    defer {
      player.stop()
      try? FileManager.default.removeItem(at: url)
    }
    player.resetSound()
    player.autoplay = false
    let original = Song(
      videoId: "weeknd", title: "Blinding Lights", artist: "The Weeknd",
      localFile: url.lastPathComponent)
    let cover = Song(
      videoId: "revelries", title: "Blinding Lights", artist: "Revelries",
      localFile: url.lastPathComponent)
    let queue = [original, cover]
    player.play(original, context: queue)
    try await Task.sleep(for: .milliseconds(300))
    player.seek(5)
    try await Task.sleep(for: .milliseconds(300))
    XCTAssertEqual(
      player.current?.id, original.id, "Seeking fired the previous audio buffer's completion")
    player.play(original, context: queue)
    try await Task.sleep(for: .milliseconds(300))
    XCTAssertEqual(player.current?.id, original.id, "Reselecting the original advanced to a cover")
    player.toggleEffect("bass")
    player.speed = 1.25
    player.pitch = 1
    try await Task.sleep(for: .milliseconds(300))
    XCTAssertEqual(
      player.current?.id, original.id, "Changing audio options must keep the recording")
  }
  func testLyricsOffsetUsesAndroidSignAndSeekInverse() {
    var settings = Settings()
    XCTAssertEqual(settings.adjustedLyricsPosition(10), 10)
    settings.setLyricsOffset(1000)
    XCTAssertEqual(settings.adjustedLyricsPosition(10), 9)
    XCTAssertEqual(settings.lyricsSeekTarget(9), 10)
    XCTAssertEqual(settings.adjustedLyricsPosition(0.5), 0)
    settings.setLyricsOffset(-1000)
    XCTAssertEqual(settings.adjustedLyricsPosition(10), 11)
    XCTAssertEqual(settings.lyricsSeekTarget(11), 10)
    XCTAssertEqual(settings.lyricsSeekTarget(0.5), 0)
    settings.setLyricsOffset(6000)
    XCTAssertEqual(settings.lyricsOffsetMs, 5000)
    settings.setLyricsOffset(-6000)
    XCTAssertEqual(settings.lyricsOffsetMs, -5000)
  }
  func testDisplayTypographyUsesSystemFonts() {
    for weight: Font.Weight in [.regular, .medium, .semibold, .bold, .heavy] {
      XCTAssertEqual(Font.bitchPlay(size: 20, weight: weight), .system(size: 20, weight: weight))
    }
    XCTAssertEqual(LyricTypography.font(size: 16), UIFont.systemFont(ofSize: 16, weight: .semibold))
  }
  func testWatchQueueKeepsCreditsAndIgnoresViewCounters() {
    let artistEndpoint: [String: Any] = [
      "browseId": "UCartist",
      "browseEndpointContextSupportedConfigs": [
        "browseEndpointContextMusicConfig": ["pageType": "MUSIC_PAGE_TYPE_ARTIST"]
      ],
    ]
    let row: [String: Any] = [
      "videoId": "reference", "title": ["runs": [["text": "Song"]]],
      "longBylineText": [
        "runs": [
          ["text": "Artist", "navigationEndpoint": ["browseEndpoint": artistEndpoint]],
          ["text": " • "], ["text": "417M views"], ["text": " • "], ["text": "2.4M likes"],
        ]
      ],
      "lengthText": ["simpleText": "3:22"],
      "thumbnail": [
        "thumbnails": [["url": "https://example.com/sleeve.jpg", "width": 100, "height": 100]]
      ],
    ]
    let songs = InnertubeParser.watchQueue(
      JSON(["contents": [["playlistPanelVideoRenderer": row]]]))
    XCTAssertEqual(songs.count, 1)
    XCTAssertEqual(songs.first?.artist, "Artist")
    XCTAssertEqual(songs.first?.artistBrowseId, "UCartist")
    XCTAssertEqual(songs.first?.durationText, "3:22")
    XCTAssertTrue(songs.first?.videoThumbnail == true)
  }
  func testTidalCanvasSkipsWrongTracksAndRequiresEveryArtist() {
    let root: [String: Any] = [
      "tracks": [
        "items": [
          [
            "title": "Other", "artists": [["name": "Beyoncé"], ["name": "Jay-Z"]],
            "album": ["videoCover": "11-22-33-44-55", "title": "Record"],
          ],
          [
            "title": "Song", "artists": [["name": "Beyoncé"]],
            "album": ["videoCover": "11-22-33-44-55", "title": "Record"],
          ],
          [
            "title": "Song", "artists": [["name": "Beyoncé"], ["name": "Jay-Z"]],
            "album": ["videoCover": "aa-bb-cc-dd-ee", "title": "Record"],
          ],
        ]
      ]
    ]
    let result = TidalCanvasSource.parse(root, title: "Song", artist: "Beyonce feat. Jay Z")
    XCTAssertEqual(result?.url.path, "/videos/aa/bb/cc/dd/ee/1280x1280.mp4")
    let song = Song(
      videoId: "test", title: "Song (Official Audio)", artist: "Beyonce & Jay Z",
      albumName: "Record")
    XCTAssertTrue(result?.matches(song) == true)
    var wrong = song
    wrong.albumName = "Other Record"
    XCTAssertFalse(result?.matches(wrong) == true)
    XCTAssertNil(TidalCanvasSource.coverURL("unknown"))
  }
  func testMobileYouTubeLyricsKeepSortedCuesAndIgnoreInvalidRows() {
    let json = JSON(["timedLyricsData": [
      ["lyricLine": "later", "cueRange": ["startTimeMilliseconds": 3000]],
      ["lyricLine": " first ", "cueRange": ["startTimeMilliseconds": "1000", "endTimeMilliseconds": "2100"]],
      ["lyricLine": "missing", "cueRange": [:]],
      ["lyricLine": " ", "cueRange": ["startTimeMilliseconds": "0"]]
    ]])
    let rows = LyricsRepository.timedYouTubeLyrics(json)
    XCTAssertEqual(rows.map(\.text), ["first", "later"])
    XCTAssertEqual(rows.map(\.time), [1, 3])
    XCTAssertEqual(rows.first?.sungUntil, 2.1)
    XCTAssertNil(rows.last?.sungUntil)
  }

  func testFreshLyricsSettingsAndResetMatchAndroidDefaults() {
    var settings = Settings()
    XCTAssertTrue(settings.syncedLyrics)
    XCTAssertTrue(settings.lyricsBlur ?? true)
    XCTAssertFalse(settings.prioritizeSyllableLyrics ?? false)
    XCTAssertFalse(settings.swipeToNext)
    XCTAssertEqual(
      LyricsSource.ordered(settings.lyricsSourceOrder, enabled: settings.lyricsSources),
      LyricsSource.allCases)
    settings.lyricsSources = [LyricsSource.lrc.rawValue]
    settings.lyricsSourceOrder = [LyricsSource.lrc.rawValue]
    settings.prioritizeSyllableLyrics = true
    settings.syncedLyrics = false
    settings.resetLyricsSources()
    XCTAssertEqual(
      LyricsSource.ordered(settings.lyricsSourceOrder, enabled: settings.lyricsSources),
      LyricsSource.allCases)
    XCTAssertFalse(settings.prioritizeSyllableLyrics ?? false)
    XCTAssertFalse(settings.syncedLyrics, "Android source reset leaves the main switch unchanged")
  }
  func testSungWordLiftSettlesAndRespectsShortNotes() {
    let held = LyricWord(start: 1, end: 3, text: "held")
    XCTAssertEqual(held.lift(at: 0.9), 0)
    XCTAssertEqual(held.lift(at: 1), 0)
    XCTAssertEqual(held.lift(at: 2), 1, accuracy: 0.001)
    XCTAssertEqual(held.lift(at: 3.35), 0.5, accuracy: 0.001)
    XCTAssertEqual(held.lift(at: 3.7), 0, accuracy: 0.001)
    let quick = LyricWord(start: 1, end: 1.1, text: "quick")
    XCTAssertLessThan(quick.lift(at: 1.1), 0.25)
  }
  func testInstrumentalGapsRespectVocalEndAndBackingVoice() {
    let rows = [
      LyricLine(
        time: 8, text: "lead", words: [LyricWord(start: 8, end: 10, text: "lead")],
        background: LyricVocal(
          time: 9, text: "echo", words: [LyricWord(start: 9, end: 13, text: "echo")])),
      LyricLine(time: 17, text: "next"),
      LyricLine(time: 30, text: "line only"),
      LyricLine(time: 45, text: "last"),
    ].withInstrumentalGaps()
    XCTAssertEqual(rows.filter(\.isGap).map(\.time), [0, 13])
    XCTAssertEqual(rows.withInstrumentalGaps().filter(\.isGap).map(\.time), [0, 13])
    XCTAssertEqual(rows.filter { !$0.isGap }.map(\.text), ["lead", "next", "line only", "last"])
  }
  func testAllLyricsSourcesKeepAndroidOrderAndDisabledSourcesStayAbsent() async throws {
    XCTAssertEqual(LyricsSource.allCases.first, .red)
    XCTAssertEqual(LyricsSource.ordered(nil, enabled: ["PAXSENIX", "MUSIXMATCH", "SIMP_MUSIC", "MEGALOBIZ"]), [])
    XCTAssertEqual(
      LyricsSource.ordered(["LRCLIB", "LRCLIB", "UNKNOWN"], enabled: ["LRCLIB", "BINI_LYRICS"]),
      [.lrc, .bini])
    let calls = LyricsSourceCalls()
    let song = Song(videoId: "test", title: "Test", artist: "Artist", thumbnailURL: nil)
    let lines = try await LyricsRepository().lyrics(
      for: song, sources: [.lrc],
      providerOverride: { source in
        await calls.started(source)
        return [LyricLine(time: 1, text: "line", source: source.label)]
      })
    XCTAssertEqual(lines.first?.source, "LRCLIB")
    let started = await calls.values()
    XCTAssertEqual(started, [.lrc])
  }
  func testLyricsRaceRespectsPriorityAndSkipsGeniusWhenTimedResultExists() async throws {
    let calls = LyricsSourceCalls()
    let song = Song(videoId: "test", title: "Test", artist: "Artist", thumbnailURL: nil)
    let result = try await LyricsRepository().lyrics(
      for: song, sources: [.bini, .better, .genius],
      providerOverride: { source in
        await calls.started(source)
        if source == .bini {
          try? await Task.sleep(for: .milliseconds(40))
          return [LyricLine(time: 1, text: "priority", source: source.label)]
        }
        return [
          LyricLine(
            time: 1, text: "word", words: [LyricWord(start: 1, end: 2, text: "word")],
            source: source.label)
        ]
      })
    XCTAssertEqual(result.first?.source, "BiniLyrics")
    let started = await calls.values()
    XCTAssertFalse(started.contains(.genius))
  }
  func testSyllablePreferenceKeepsLookingPastLineTimedResult() async throws {
    let song = Song(videoId: "test", title: "Test", artist: "Artist", thumbnailURL: nil)
    let result = try await LyricsRepository().lyrics(
      for: song, sources: [.bini, .better], prioritizeSyllables: true,
      providerOverride: { source in
        if source == .bini { return [LyricLine(time: 1, text: "line", source: source.label)] }
        return [
          LyricLine(
            time: 1, text: "word", words: [LyricWord(start: 1, end: 2, text: "word")],
            source: source.label)
        ]
      })
    XCTAssertEqual(result.first?.source, "BetterLyrics")
  }
  func testAdditionalProviderFormatsRetainTimingAndCleanGeniusHTML() throws {
    let pax =
      #"{"data":{"content":[{"timestamp":1000,"text":[{"text":"e","timestamp":1000,"endtime":1200,"part":true},{"text":"nough","timestamp":2000,"endtime":3000,"part":false}]}]}}"#
    let paxLines = PaxSenixLyricsSource.parseResponse(pax)
    XCTAssertEqual(paxLines.first?.text, "enough")
    XCTAssertEqual(paxLines.first?.words.first?.syllables.count, 2)
    let karaoke = KaraokeLyrics.parse("[1000,2000](1000,200)I (1200,800)sing")
    XCTAssertEqual(karaoke.first?.words.map(\.text), ["I", "sing"])
    XCTAssertEqual(karaoke.first?.words.last?.end ?? 0, 2, accuracy: 0.001)
    let rich = MusixmatchLyricsSource.parseRich(
      #"[{"ts":1,"te":4,"x":"enough","l":[{"c":"e","o":0},{"c":"nough ","o":1}]}]"#)
    XCTAssertEqual(rich.first?.words.first?.syllables.count, 2)
    let genius = GeniusLyricsSource.parseHTML(
      #"<div data-lyrics-container="true"><div data-exclude-from-selection="true">3 Contributors</div>[Verse 1]<br/>I &amp; you<br/><p>Sing</p><button>Ignore</button></div>"#
    )
    XCTAssertEqual(
      genius.filter { !$0.text.isEmpty }.map(\.text), ["[Verse 1]", "I & you", "Sing"])
    let sung = (1...35).map { String(format: "[00:%02d.00]Sung line %d", $0, $0) }.joined(
      separator: "\n")
    XCTAssertEqual(
      LyricsRepository.stripKuGouCredits(
        "[00:00.00]Composer: Somebody\n" + sung + "\n[00:40.00]Producer: Somebody"), sung)

  }

  func testLyricsPlusKeepsSyllableTimingAndProviderEnvelope() throws {
    let data = try JSONSerialization.data(withJSONObject: [
      "lyrics": [
        [
          "time": 1000, "duration": 3000,
          "syllabus": [
            ["text": "e", "time": 1000, "duration": 200],
            ["text": "nough ", "time": 2000, "duration": 1000],
          ],
        ]
      ]
    ])
    let lines = LyricsRepository.parseLyricsPlus(data)
    XCTAssertEqual(lines.first?.text, "enough")
    XCTAssertEqual(lines.first?.words.first?.syllables.count, 2)
    XCTAssertEqual(lines.first?.words.first?.progress(at: 1.5) ?? 0, 1.0 / 6, accuracy: 0.001)
    XCTAssertEqual(lines.first?.source, "LyricsPlus")
    XCTAssertEqual(LyricsRepository.providerContent("{\"data\":{\"ttml\":\"<tt/>\"}}"), "<tt/>")
    let cjk = LyricTiming.words([
      TimedLyricRun(start: 1, end: 2, raw: "你"), TimedLyricRun(start: 2, end: 3, raw: "好"),
    ])
    XCTAssertEqual(cjk.map(\.text), ["你", "好"])
  }

  func testLyricsPlusSeparatesBackingWordsAndHoldsTheFocusThroughTheirEnd() throws {
    let data = Data("""
      {"lyrics":[
        {"time":21913,"duration":4312,"syllabus":[
          {"time":21913,"duration":2054,"text":"Lead "},
          {"time":24040,"duration":560,"text":"Small ","isBackground":true},
          {"time":24600,"duration":1625,"text":"reply","isBackground":true}]},
        {"time":26225,"duration":3000,"syllabus":[{"time":26225,"duration":2048,"text":"Next"}]}
      ]}
      """.utf8)
    let lines = LyricsRepository.parseLyricsPlus(data)
    XCTAssertEqual(lines.count, 2)
    let first = try XCTUnwrap(lines.first)
    XCTAssertEqual(first.text, "Lead")
    XCTAssertEqual(first.background?.text, "Small reply")
    XCTAssertEqual(first.words.last?.end ?? 0, 23.967, accuracy: 0.001)
    XCTAssertEqual(first.background?.words.last?.end ?? 0, 26.225, accuracy: 0.001)
    XCTAssertEqual(LyricTiming.presentationFocus(lines, position: 26.224), 0)
    XCTAssertEqual(LyricTiming.presentationFocus(lines, position: 26.225), 1)
  }

  func testOverlappingBackingWordsKeepTheEarlierRowActiveThroughTheLongestWord() {
    let lines = [
      LyricLine(time: 1, text: "Lead", words: [.init(start: 1, end: 2, text: "Lead")],
        background: .init(time: 2, text: "Long short", words: [
          .init(start: 2, end: 6, text: "Long"),
          .init(start: 3, end: 4, text: "short"),
        ])),
      LyricLine(time: 4, text: "Next", words: [.init(start: 4, end: 7, text: "Next")]),
    ]
    let active = LyricTiming.activeRows(lines, position: 5)
    XCTAssertEqual(active, [0, 1])
    XCTAssertEqual(LyricTiming.presentationFocus(lines, position: 5), 0)
    XCTAssertEqual(LyricTiming.nextPresentationBoundary(lines, after: 5, activeRows: active), 6)
    XCTAssertEqual(LyricTiming.activeRows(lines, position: 6), [1])
    XCTAssertEqual(LyricTiming.presentationFocus(lines, position: 6), 1)
  }

  func testOfflineLyricsPlusMigrationKeepsOldTimingsUntilAReplacementArrives() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let store = OfflineLyricsStore(root: root)
    let song = Song(videoId: "offline-lyric-migration", title: "Test", artist: "Test")
    defer { try? FileManager.default.removeItem(at: root) }
    try await store.download(song) { source in
      source == .plus ? [.init(time: 1, text: "Old")] : []
    }
    let file = try XCTUnwrap(FileManager.default.contentsOfDirectory(at: root,
      includingPropertiesForKeys: nil).first)
    let raw = try JSONSerialization.jsonObject(with: Data(contentsOf: file))
    var legacy = try XCTUnwrap(raw as? [String: Any])
    legacy.removeValue(forKey: "lyricsPlusFormat")
    try JSONSerialization.data(withJSONObject: legacy).write(to: file)
    let old = await store.cached(song)
    XCTAssertEqual(old?.sources[.plus]?.first?.text, "Old")
    XCTAssertEqual(old?.needsLyricsPlusRefresh, true)
    await store.replaceLyricsPlus([], for: song)
    let retained = await store.cached(song)
    XCTAssertEqual(retained?.sources[.plus]?.first?.text, "Old")
    await store.replaceLyricsPlus([.init(time: 1, text: "New")], for: song)
    let current = await store.cached(song)
    XCTAssertEqual(current?.sources[.plus]?.first?.text, "New")
    XCTAssertEqual(current?.needsLyricsPlusRefresh, false)
  }

  func testTTMLPreservesSyllablesBackingAndAgents() {
    let text = """
      <tt xmlns:ttm="http://www.w3.org/ns/ttml#metadata"><head><ttm:agent xml:id="v1" type="person"/><ttm:agent xml:id="v2" type="person"/></head><body><div>
      <p begin="1s" end="4s" ttm:agent="v1"><span begin="1s" end="1.2s">e</span><span begin="2s" end="3s">nough</span> <span ttm:role="x-bg"><span begin="2.2s" end="3.4s">oh</span></span><span ttm:role="x-translation">ignored</span></p>
      <p begin="4s" end="5s" ttm:agent="v2"><span begin="4s" end="5s">you</span></p>
      </div></body></tt>
      """
    let lines = TTMLLyrics.parse(text)
    XCTAssertEqual(lines.count, 2)
    XCTAssertEqual(lines[0].text, "enough")
    XCTAssertEqual(lines[0].words[0].syllables.count, 2)
    XCTAssertEqual(lines[0].words[0].progress(at: 1.5), 1.0 / 6, accuracy: 0.001)
    XCTAssertEqual(lines[0].background?.text, "oh")
    XCTAssertFalse(lines[0].alignedEnd)
    XCTAssertTrue(lines[1].alignedEnd)
    XCTAssertEqual(TTMLLyrics.time("1:02:03.4") ?? 0, 3723.4, accuracy: 0.001)
    XCTAssertTrue(TTMLLyrics.parse("<!DOCTYPE tt><tt/>").isEmpty)
  }

  func testRichLyricsPreserveWordTimesAndDecodeEntities() {
    let rows = LyricsRepository.shared.parseEnhanced(
      "[00:27.39]<00:27.39>I <00:27.54>been <00:27.74>try<00:27.90>na <00:28.07>call\n[00:29.00]<00:29.00>You&#x27;re "
    )
    XCTAssertEqual(rows.first?.text, "I been tryna call")
    XCTAssertEqual(rows.first?.words.map(\.text), ["I", "been", "tryna", "call"])
    XCTAssertEqual(rows.first?.words.first?.start ?? 0, 27.39, accuracy: 0.001)
    XCTAssertEqual(rows.first?.words[2].end ?? 0, 28.07, accuracy: 0.001)
    XCTAssertEqual(rows.last?.text, "You're")
  }

  func testPlaylistContinuationKeepsShelfTokenAndExcludesSuggestedRows() {
    func row(_ id: String) -> [String: Any] {
      [
        "musicResponsiveListItemRenderer": [
          "playlistItemData": ["videoId": id],
          "flexColumns": [
            ["musicResponsiveListItemFlexColumnRenderer": ["text": ["runs": [["text": id]]]]]
          ],
        ]
      ]
    }
    let page = DetailPage(
      browseId: "VLtest", title: "Playlist", subtitle: "", thumbnailURL: nil, kind: .playlist,
      songs: [], sections: [], description: nil)
    let root = JSON([
      "continuationContents": [
        "musicPlaylistShelfContinuation": [
          "contents": [row("actual")],
          "continuations": [["nextContinuationData": ["continuation": "next-page"]]],
        ],
        "musicShelfContinuation": ["contents": [row("suggestion")]],
      ]
    ])
    let result = InnertubeParser.detailContinuation(root, page: page)
    XCTAssertEqual(result.songs.map(\.videoId), ["actual"])
    XCTAssertEqual(result.token, "next-page")
    let appended = JSON([
      "onResponseReceivedActions": [
        ["appendContinuationItemsAction": ["continuationItems": [
          row("playlist-row"),
          ["continuationItemRenderer": ["continuationEndpoint": [
            "continuationCommand": ["token": "playlist-next"]
          ]]],
        ]]],
      ],
      "relatedSuggestions": ["musicShelfRenderer": [
        "contents": [row("recommendation")],
        "continuations": [["nextContinuationData": ["continuation": "suggestions-next"]]],
      ]],
    ])
    let appendedResult = InnertubeParser.detailContinuation(appended, page: page)
    XCTAssertEqual(appendedResult.songs.map(\.videoId), ["playlist-row"])
    XCTAssertEqual(appendedResult.token, "playlist-next")

  }

  @MainActor
  func testAddingQueueTracksKeepsCurrentAndPreservesDuplicates() {
    func song(_ id: String) -> Song {
      Song(videoId: id, title: id, artist: "Test", thumbnailURL: nil)
    }
    let player = PlayerModel()
    player.playQueue([song("a"), song("b")])
    player.addToQueue([song("x"), song("x")], playNext: true)
    XCTAssertEqual(player.current?.videoId, "a")
    XCTAssertEqual(player.queue.map(\.videoId), ["a", "x", "x", "b"])
    player.addToQueue([song("z")])
    XCTAssertEqual(player.queue.map(\.videoId), ["a", "x", "x", "z", "b"])
    player.stop()
  }

  func testHomeDropsWidescreenVideosAndKeepsCatalogueTracks() {
    func item(_ id: String, _ width: Int, _ height: Int) -> [String: Any] {
      [
        "musicTwoRowItemRenderer": [
          "title": ["runs": [["text": id]]],
          "navigationEndpoint": ["watchEndpoint": ["videoId": id]],
          "thumbnailRenderer": [
            "musicThumbnailRenderer": [
              "thumbnail": [
                "thumbnails": [
                  ["url": "https://example.test/\(id).jpg", "width": width, "height": height]
                ]
              ]
            ]
          ],
        ]
      ]
    }
    let root = JSON([
      "musicCarouselShelfRenderer": [
        "contents": [item("video", 640, 360), item("catalogue", 544, 544)]
      ]
    ])
    XCTAssertEqual(InnertubeParser.home(root).flatMap(\.items).map(\.videoId), ["catalogue"])
  }

  func testHomePlaylistUsesOwnBrowseEndpointAndArtwork() {
    let root = JSON([
      "musicCarouselShelfRenderer": [
        "header": ["title": ["text": "Mixes"]],
        "contents": [
          [
            "musicTwoRowItemRenderer": [
              "title": ["runs": [["text": "Playlist"]]],
              "navigationEndpoint": ["browseEndpoint": ["browseId": "VLplaylist"]],
              "overlay": ["watchEndpoint": ["videoId": "overlay-track"]],
              "subtitle": [
                "runs": [
                  [
                    "text": "Artist",
                    "navigationEndpoint": ["browseEndpoint": ["browseId": "UCartist"]],
                  ]
                ]
              ],
              "thumbnailRenderer": [
                "musicThumbnailRenderer": [
                  "thumbnail": [
                    "thumbnails": [
                      ["url": "https://example.test/small.jpg", "width": 60, "height": 60],
                      ["url": "https://example.test/large.jpg", "width": 600, "height": 600],
                    ]
                  ]
                ]
              ],
              "menu": [
                "thumbnails": [
                  ["url": "https://example.test/avatar.jpg", "width": 1000, "height": 1000]
                ]
              ],
            ]
          ]
        ],
      ]
    ])
    let item = InnertubeParser.home(root).first?.items.first
    XCTAssertEqual(item?.browseId, "VLplaylist")
    XCTAssertNil(item?.videoId)
    XCTAssertEqual(item?.thumbnailURL?.lastPathComponent, "large.jpg")
  }

  func testPlaylistDetailUsesResponsiveHeaderAndExcludesSuggestions() {
    func row(_ id: String) -> [String: Any] {
      [
        "musicResponsiveListItemRenderer": [
          "playlistItemData": ["videoId": id],
          "flexColumns": [
            ["musicResponsiveListItemFlexColumnRenderer": ["text": ["runs": [["text": id]]]]]
          ],
        ]
      ]
    }
    let root = JSON([
      "header": [
        "musicResponsiveHeaderRenderer": [
          "title": ["runs": [["text": "Actual playlist"]]],
          "straplineTextOne": ["runs": [["text": "Playlist credit"]]],
          "subtitle": ["runs": [["text": "Playlist • 2026"]]],
          "thumbnail": [
            "thumbnails": [["url": "https://example.test/cover.jpg", "width": 500, "height": 500]]
          ],
        ]
      ],
      "contents": ["musicPlaylistShelfRenderer": ["contents": [row("member")]]],
      "suggestions": ["musicShelfRenderer": ["contents": [row("suggested")]]],
    ])
    let page = InnertubeParser.detail(root, browseId: "VLplaylist")
    XCTAssertEqual(page.title, "Actual playlist")
    XCTAssertEqual(page.subtitle, "Playlist credit • Playlist • 2026")
    XCTAssertEqual(page.songs.map(\.videoId), ["member"])
    XCTAssertEqual(page.thumbnailURL?.lastPathComponent, "cover.jpg")
  }

  func testLyricsQueryPreservesRecordingVariantsLikeAndroid() {
    XCTAssertEqual(
      LyricsRepository.titleForSearch("Dracula (feat. JENNIE) (Official Audio)"), "Dracula")
    for variant in ["Remix", "Live", "Acoustic", "Remastered 2011", "Sped Up"] {
      XCTAssertEqual(
        LyricsRepository.titleForSearch("Song [\(variant)] (Official Video)"), "Song [\(variant)]")
    }
    XCTAssertEqual(LyricsRepository.artistForSearch("Artist - Topic"), "Artist")
    XCTAssertEqual(LyricsRepository.titleForSearch("(Official Audio)"), "(Official Audio)")
  }

  func testAppleCanvasMatchingRejectsWrongArtistAndCompilations() {
    func hit(_ title: String, _ artist: String, _ album: String) -> [String: Any] {
      ["attributes": ["name": title, "artistName": artist, "albumName": album]]
    }
    XCTAssertEqual(
      AppleCanvasSource.score(
        hit("Blinding Lights", "The Weeknd", "After Hours"), title: "Blinding Lights",
        artist: "The Weeknd", album: "After Hours"), 45)
    XCTAssertNil(
      AppleCanvasSource.score(
        hit("Blinding Lights", "Other Artist", "After Hours"), title: "Blinding Lights",
        artist: "The Weeknd", album: "After Hours"))
    XCTAssertNil(
      AppleCanvasSource.score(
        hit("Blinding Lights", "The Weeknd", "Apple Music Essentials"), title: "Blinding Lights",
        artist: "The Weeknd", album: nil))
    let motion = AppleCanvasSource.motion([
      "motionDetailTall": ["video": "https://example.test/tall.m3u8"],
      "motionDetailRaw": ["video": "https://example.test/raw.m3u8"],
      "motionDetailSquare": ["video": "https://example.test/square.m3u8"],
    ])
    XCTAssertEqual(motion?.url.lastPathComponent, "square.m3u8")
    XCTAssertEqual(motion?.fallbackURL?.lastPathComponent, "raw.m3u8")
    XCTAssertEqual(motion?.portraitURL?.lastPathComponent, "tall.m3u8")
  }

  func testAndroidMeshPreservesSolidArtworkAndDarkFloor() {
    let fixtures: [(UInt32, UInt32)] = [
      (0xffff_0000, 0xffff_0000), (0xffff_ffff, 0xffff_ffff), (0xff00_0000, 0xff0b_0b0b),
    ]
    for (input, expected) in fixtures {
      let pixels = KotlinIntArray(size: 36)
      for index in 0..<36 { pixels.set(index: Int32(index), value: Int32(bitPattern: input)) }
      let result = ArtworkMeshKt.artworkMesh(pixels: pixels, width: 6, height: 6, imageUrl: "solid")
      XCTAssertEqual(result.size, 1024)
      for index in 0..<1024 {
        XCTAssertEqual(UInt32(bitPattern: result.get(index: Int32(index))), expected)
      }
    }
  }

  func testProbeDeadlineStopsAResponseThatKeepsSendingBytes() async throws {
    do {
      try await InnertubeClient.withProbeDeadline(.milliseconds(40), offset: 1_048_576) {
        while true { try await Task.sleep(for: .milliseconds(5)) }
      }
      XCTFail("The probe must expire even while the response makes progress")
    } catch let error as NetworkError {
      XCTAssertEqual(error, .download(URLError.timedOut.rawValue, 1_048_576))
    }
    try await InnertubeClient.withProbeDeadline(.seconds(1), offset: 0) {}
  }

  func testStreamProbeChecksBeyondAuthorizationBoundary() {
    XCTAssertEqual(
      InnertubeClient.probeRange(contentLength: 4 * 1024 * 1024), 1_048_576...2_097_151)
    XCTAssertEqual(
      InnertubeClient.probeRange(contentLength: 4 * 1024 * 1024, chunkSize: 512 * 1024),
      1_048_576...1_572_863)
    XCTAssertEqual(
      InnertubeClient.probeRange(contentLength: 4 * 1024 * 1024, chunkSize: 2 * 1024 * 1024),
      1_048_576...3_145_727)
    XCTAssertEqual(InnertubeClient.probeRange(contentLength: 8192), 0...8191)
    XCTAssertEqual(InnertubeClient.probeRange(contentLength: 32768), 0...32767)
    XCTAssertEqual(InnertubeClient.probeRange(contentLength: nil), 0...1_048_575)
  }

  func testExplorePreservesCategoryParamsAndRemovesDuplicateShortcuts() {
    func grid(_ title: String, _ labels: [(String, String)]) -> [String: Any] {
      [
        "gridRenderer": [
          "header": ["gridHeaderRenderer": ["title": ["runs": [["text": title]]]]],
          "items": labels.map { label, params in
            [
              "musicNavigationButtonRenderer": [
                "buttonText": ["runs": [["text": label]]],
                "clickCommand": [
                  "browseEndpoint": [
                    "browseId": "FEmusic_moods_and_genres_category", "params": params,
                  ]
                ],
                "solid": ["leftStripeColor": "4291586645"],
              ]
            ] as [String: Any]
          },
        ]
      ]
    }
    let root = JSON([
      "contents": [
        "singleColumnBrowseResultsRenderer": [
          "tabs": [
            [
              "tabRenderer": [
                "content": [
                  "sectionListRenderer": [
                    "contents": [
                      grid("For you", [("Chill", "chill")]),
                      grid("Moods", [("Chill", "chill"), ("Focus", "focus")]),
                    ]
                  ]
                ]
              ]
            ]
          ]
        ]
      ]
    ])
    let sections = InnertubeParser.moodsAndGenres(root)
    XCTAssertEqual(sections.map(\.title), ["Moods"])
    XCTAssertEqual(sections.first?.items.map(\.params), ["chill", "focus"])
    XCTAssertEqual(Set(sections.first!.items.map(\.id)).count, 2)
    XCTAssertEqual(sections.first?.items.first?.stripeColor, 4_291_586_645)
  }

  @MainActor
  func testCancellingThenImmediatelyRetryingWaitsForOldWorkerAndCommitsOnlyTheRetry() async throws {
    let state = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let app = AppModel(stateURL: state, scrobblePreferences: nil, networkMetered: { false },
      cacheArtwork: { _ in nil }, downloadAudio: { _, progress in
        progress(0.2)
        try? await Task.sleep(for: .milliseconds(150))
        let output = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".m4a")
        try Data([4, 5, 6]).write(to: output)
        progress(1)
        return output
      }, sessionIsSignedIn: { false })
    defer {
      for record in app.downloads { app.removeDownload(record) }
      try? FileManager.default.removeItem(at: state)
    }
    let track = Song(videoId: "immediate-retry", title: "Retry", artist: "Reference")
    XCTAssertTrue(app.download(track))
    await Task.yield()
    app.cancelDownload(track.id)
    XCTAssertTrue(app.download(track), "An explicit retry must not be lost while the old transport stops")
    XCTAssertFalse(app.download(track), "Repeated taps must not create duplicate workers")
    for _ in 0..<150 where app.downloadStates[track.id] != .complete {
      try await Task.sleep(for: .milliseconds(10))
    }
    XCTAssertEqual(app.downloadStates[track.id], .complete)
    XCTAssertEqual(app.downloads.count, 1)
    XCTAssertEqual(app.downloadedSongIDs, [track.id])
    XCTAssertEqual(try Data(contentsOf: XCTUnwrap(app.downloads.first).fileURL), Data([4, 5, 6]))
  }

  @MainActor
  func testCancelledDownloadNeverCommitsFileEvenIfTransportFinishes() async throws {
    let stateURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let output = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
      .appendingPathExtension("m4a")
    try Data([1, 2, 3]).write(to: output)
    defer {
      try? FileManager.default.removeItem(at: stateURL)
      try? FileManager.default.removeItem(at: output)
    }
    let app = AppModel(
      stateURL: stateURL,
      downloadAudio: { _, progress in
        progress(0.5)

        try? await Task.sleep(for: .milliseconds(100))
        return output
      })
    let song = Song(videoId: "cancel-test", title: "Cancel", artist: "Test")
    app.download(song)
    await Task.yield()
    app.cancelDownload(song.id)
    try await Task.sleep(for: .milliseconds(200))
    XCTAssertTrue(app.downloads.isEmpty)
    XCTAssertEqual(app.downloadStates[song.id], .cancelled)
    XCTAssertFalse(FileManager.default.fileExists(atPath: output.path))
  }

  @MainActor
  func testRedownloadingMissingFileUnderSameNameKeepsNewAudio() async throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let app = AppModel(stateURL: directory.appendingPathComponent("state"), scrobblePreferences: nil,
      networkMetered: { false }, cacheArtwork: { _ in nil }, downloadLyrics: { _ in },
      downloadAudio: { _, _ in
        let file = directory.appendingPathComponent("new.m4a")
        try Data([1, 2, 3]).write(to: file)
        return file
      }, sessionIsSignedIn: { false })
    let song = Song(videoId: UUID().uuidString, title: UUID().uuidString, artist: "Artist")
    let record = DownloadRecord(song: song, fileName: "Artist - " + song.title + ".m4a", downloadedAt: .now)
    app.downloads = [record]
    defer {
      for record in app.downloads { app.removeDownload(record) }
      try? FileManager.default.removeItem(at: directory)
    }
    XCTAssertTrue(app.download(song))
    for _ in 0..<100 where app.downloadStates[song.id] != .complete {
      try await Task.sleep(for: .milliseconds(10))
    }
    XCTAssertEqual(app.downloadStates[song.id], .complete)
    XCTAssertEqual(app.downloads.first?.fileURL, record.fileURL)
    XCTAssertEqual(try Data(contentsOf: record.fileURL), Data([1, 2, 3]))
  }

  @MainActor
  func testFailedDownloadCanRetryAndRestoreItsOfflineFile() async throws {
    let stateURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let temporary = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
      .appendingPathExtension("m4a")
    try Data([1, 2, 3]).write(to: temporary)
    let transport = RetryDownloadTransport(output: temporary)
    let app = AppModel(
      stateURL: stateURL,
      cacheArtwork: { _ in nil },
      downloadAudio: { _, progress in
        let result = try await transport.download()
        progress(1)
        return result
      })
    defer {
      for record in app.downloads { app.removeDownload(record) }
      try? FileManager.default.removeItem(at: stateURL)
      try? FileManager.default.removeItem(at: temporary)
    }
    let song = Song(
      videoId: "retry-test", title: "Retry", artist: "Test",
      thumbnailURL: URL(string: "https://example.invalid/unavailable-cover"))
    app.download(song)
    for _ in 0..<100 {
      if case .failed = app.downloadStates[song.id] { break }
      try await Task.sleep(for: .milliseconds(10))
    }
    guard case .failed = app.downloadStates[song.id] else {
      return XCTFail("Expected failed download")
    }
    app.retryDownload(song.id)
    for _ in 0..<100 where app.downloadStates[song.id] != .complete {
      try await Task.sleep(for: .milliseconds(10))
    }
    XCTAssertEqual(app.downloadStates[song.id], .complete)
    let record = try XCTUnwrap(app.downloads.first)
    XCTAssertTrue(FileManager.default.fileExists(atPath: record.fileURL.path))
    XCTAssertEqual(record.offlineSong.videoId, song.videoId)
    XCTAssertEqual(record.song.thumbnailURL, song.thumbnailURL)
    XCTAssertEqual(record.offlineSong.localFile, "Downloads/" + record.fileName)
    let restored = AppModel(stateURL: stateURL)
    XCTAssertEqual(restored.downloads, [record])
    XCTAssertEqual(restored.downloadStates[song.id], .complete)
    app.download(song)
    let attempts = await transport.count()
    XCTAssertEqual(attempts, 2)
  }

  @MainActor
  func testFavoritePassageBeyondLoadedPreviewNeverStartsAtTheBeginning() async throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let preview = folder.appendingPathComponent("preview.caf")
    let complete = folder.appendingPathComponent("complete.caf")
    let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 2)!
    for (url, frames) in [(preview, 44_100), (complete, 441_000)] {
      let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frames))!
      buffer.frameLength = buffer.frameCapacity
      let output = try AVAudioFile(forWriting: url, settings: format.settings)
      try output.write(from: buffer)
    }
    let player = PlayerModel()
    defer { player.stop() }
    player.favoritePassage = { _ in FavoritePassage(start: 5, end: 7) }
    let song = Song(videoId: "partial-passage", title: "Partial", artist: "Test", durationText: "0:10")
    let result = try await player.preferredStartupForAudit(song: song, previewURL: preview, completeURL: complete)
    XCTAssertTrue(result.waiting, "The incomplete head must remain silent until the selected passage is available")
    XCTAssertEqual(result.before, 5, accuracy: 0.001)
    XCTAssertEqual(result.after, 5, accuracy: 0.001)
    XCTAssertTrue(player.isPlaying)
  }

  @MainActor
  func testFavoritePassageStartsAtSelectedSampleAndAdvancesAtItsEnd() async throws {
    let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    let url = documents.appendingPathComponent(UUID().uuidString + ".caf")
    defer { try? FileManager.default.removeItem(at: url) }
    let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 2)!
    let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 441_000)!
    buffer.frameLength = buffer.frameCapacity
    do { let audio = try AVAudioFile(forWriting: url, settings: format.settings); try audio.write(from: buffer) }
    let first = Song(videoId: "local:passage", title: "Passage", artist: "Test", localFile: url.lastPathComponent)
    let next = Song(videoId: "local:following", title: "Following", artist: "Test", localFile: url.lastPathComponent)
    let player = PlayerModel()
    defer { player.stop() }
    player.favoritePassage = { $0 == first.id ? FavoritePassage(start: 5, end: 5.5) : nil }
    player.playQueue([first, next])
    for _ in 0..<100 where player.loadState != .ready { try await Task.sleep(for: .milliseconds(20)) }
    XCTAssertEqual(player.current?.id, first.id)
    XCTAssertGreaterThanOrEqual(player.position, 5)
    XCTAssertLessThan(player.position, 5.5)
    for _ in 0..<100 where player.current?.id == first.id { try await Task.sleep(for: .milliseconds(20)) }
    XCTAssertEqual(player.current?.id, next.id)
    XCTAssertLessThan(player.position, 2)
    player.playQueue([first, next])
    for _ in 0..<100 where player.loadState != .ready { try await Task.sleep(for: .milliseconds(20)) }
    player.auditionFavoritePassage(start: 2, end: 2.4)
    XCTAssertGreaterThanOrEqual(player.position, 2)
    XCTAssertLessThan(player.position, 2.4)
    try await Task.sleep(for: .milliseconds(800))
    XCTAssertEqual(player.current?.id, first.id)
    XCTAssertFalse(player.isPlaying, "Audition must stop at its end without starting the next track")
    player.playQueue([next])
    for _ in 0..<100 where player.loadState != .ready { try await Task.sleep(for: .milliseconds(20)) }
    player.endFavoritePassageAudition()
    XCTAssertTrue(player.playWhenReady, "Closing an old audition must not pause a different track")
    player.playQueue([next, first], start: 1)
    for _ in 0..<100 where player.loadState != .ready { try await Task.sleep(for: .milliseconds(20)) }
    player.previous()
    XCTAssertEqual(player.current?.id, next.id, "Previous uses time elapsed inside the passage")
    player.favoritePassage = { _ in FavoritePassage(start: 5, end: 5.5, enabled: false) }
    player.playQueue([first])
    for _ in 0..<100 where player.loadState != .ready { try await Task.sleep(for: .milliseconds(20)) }
    XCTAssertLessThan(player.position, 1, "A disabled passage must play the full recording")
    player.seek(8)
    player.favoritePassage = { _ in FavoritePassage(start: 1, end: 2) }
    player.favoritePassageDidChange(for: first.id)
    XCTAssertEqual(player.position, 1, accuracy: 0.001, "New bounds apply to the loaded recording immediately")
    player.favoritePassage = { _ in nil }
    player.favoritePassageDidChange(for: first.id)
    player.seek(8)
    XCTAssertEqual(player.position, 8, accuracy: 0.001, "Removing the passage releases the previous bounds")
  }

  @MainActor
  func testAutoplayOffStillPlaysRemainingQueueTracks() async throws {
    let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    let first = documents.appendingPathComponent(UUID().uuidString + ".caf")
    let second = documents.appendingPathComponent(UUID().uuidString + ".caf")
    defer {
      try? FileManager.default.removeItem(at: first)
      try? FileManager.default.removeItem(at: second)
    }
    let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 2)!
    for (url, frames) in [(first, 8_820), (second, 132_300)] {
      let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frames))!
      buffer.frameLength = buffer.frameCapacity
      let file = try AVAudioFile(forWriting: url, settings: format.settings)
      try file.write(from: buffer)
    }
    let player = PlayerModel()
    defer { player.stop() }
    player.autoplay = false
    player.playQueue([
      Song(
        videoId: "local:first", title: "First", artist: "Test", localFile: first.lastPathComponent),
      Song(
        videoId: "local:second", title: "Second", artist: "Test",
        localFile: second.lastPathComponent),
    ])
    try await Task.sleep(for: .milliseconds(800))
    XCTAssertEqual(player.index, 1, "Disabling recommendations must not stop the existing queue")
    XCTAssertEqual(player.current?.id, "local:second")
  }

  @MainActor
  func testShuffleKeepsCurrentAndRestoresUpcomingOrderIncludingDuplicates() {
    let player = PlayerModel()
    defer { player.stop() }
    let first = Song(videoId: "first", title: "First", artist: "Test")
    let duplicate = Song(videoId: "repeat", title: "Repeated", artist: "Test")
    let last = Song(videoId: "last", title: "Last", artist: "Test")
    let songs = [first, duplicate, duplicate, last]
    player.queue = songs
    player.index = 1
    player.shuffle = true
    XCTAssertEqual(player.current?.id, duplicate.id)
    XCTAssertEqual(player.queue.count, songs.count)
    XCTAssertEqual(Array(player.queue.prefix(2)), Array(songs.prefix(2)))
    player.shuffle = false
    XCTAssertEqual(player.queue, songs)
    XCTAssertEqual(player.index, 1)
  }

  func testSyncedLyricsSupportMultipleTimestampsAndSortRows() async {
    let rows = LyricsRepository.shared.parseSynced(
      "[00:10.50]Second\n[00:01.25][00:03.00]First")
    XCTAssertEqual(rows.map(\.text), ["First", "First", "Second"])
    XCTAssertEqual(rows.map(\.time), [1.25, 3, 10.5])
  }

  func testLineSyncedFallbackDecodesProviderEntitiesOnceWithoutChangingTimestamps() {
    let rows = LyricsRepository.shared.parseSynced(
      "[01:12.082]I&apos;m drowning &amp; singing\n[01:18.093]You&#39;re the one &#x1D11E;\n[01:22.455]&amp;apos; stays literal"
    )
    XCTAssertEqual(
      rows.map(\.text), ["I'm drowning & singing", "You're the one 𝄞", "&apos; stays literal"])
    XCTAssertEqual(rows.map(\.time), [72.082, 78.093, 82.455])
  }

  func testPlainLyricsAreKeptInsteadOfBeingDiscarded() async {
    let rows = LyricsRepository.shared.parsePlain("Line one\n\nLine two")
    XCTAssertEqual(rows.map(\.text), ["Line one", "Line two"])
    XCTAssertTrue(rows.allSatisfy { $0.time < 0 })
  }

  func testLyricsCanBeFetchedForARealNetworkTrack() async throws {
    let song = Song(
      videoId: "fHI8X4OXluQ", title: "Blinding Lights", artist: "The Weeknd",
      thumbnailURL: nil, durationText: "3:20", albumName: "After Hours",
      albumBrowseId: nil, artistBrowseId: nil, localFile: nil)
    let rows = try await LyricsRepository.shared.lyrics(for: song, preferSynced: true)
    XCTAssertGreaterThan(rows.count, 10)
  }

  func testSubtitleTypeLabelIsNeverUsedAsArtist() {
    for counter in ["2,3 k lectures", "951 lectures", "1,2 M vues", "1.2B plays", "417M views", "2.4M likes"] {
      XCTAssertNil(InnertubeParser.artistFromSubtitle(counter))
    }
    XCTAssertEqual(InnertubeParser.artistFromSubtitle("2,3 k lectures • Roch Voisine"), "Roch Voisine")
    XCTAssertEqual(InnertubeParser.artistFromSubtitle("24kGoldn"), "24kGoldn")
    XCTAssertEqual(
      InnertubeParser.artistFromSubtitle("Song • Billie Eilish • 1.2B plays"), "Billie Eilish")
    XCTAssertNil(InnertubeParser.artistFromSubtitle("Song • 1.2B plays • 3:42"))
  }

  func testAlbumHeaderCreditsFillSparseTrackRows() {
    let root = JSON([
      "musicDetailHeaderRenderer": [
        "title": ["runs": [["text": "Test Album"]]],
        "thumbnail": ["thumbnails": [["url": "https://example.test/album-sleeve.jpg"]]],
        "subtitle": [
          "runs": [
            [
              "text": "Test Artist",
              "navigationEndpoint": [
                "browseEndpoint": [
                  "browseId": "UC_artist",
                  "browseEndpointContextSupportedConfigs": [
                    "browseEndpointContextMusicConfig": [
                      "pageType": "MUSIC_PAGE_TYPE_ARTIST"
                    ]
                  ],
                ]
              ],
            ]
          ]
        ],
      ],
      "contents": [
        [
          "musicResponsiveListItemRenderer": [
            "playlistItemData": ["videoId": "abcdefghijk"],
            "flexColumns": [
              [
                "musicResponsiveListItemFlexColumnRenderer": [
                  "text": ["runs": [["text": "Real Track"]]]
                ]
              ]
            ],
            "fixedColumns": [
              [
                "musicResponsiveListItemFixedColumnRenderer": [
                  "text": ["runs": [["text": "3:21"]]]
                ]
              ]
            ],
          ]
        ]
      ],
    ])
    let page = InnertubeParser.detail(root, browseId: "MPRE_test")
    XCTAssertEqual(page.songs.first?.title, "Real Track")
    XCTAssertEqual(page.songs.first?.artist, "Test Artist")
    XCTAssertEqual(page.songs.first?.artistBrowseId, "UC_artist")
    XCTAssertEqual(page.songs.first?.albumName, "Test Album")
    XCTAssertEqual(page.songs.first?.albumBrowseId, "MPRE_test")
    XCTAssertEqual(page.songs.first?.thumbnailURL, page.thumbnailURL)
    XCTAssertNotNil(page.songs.first?.thumbnailURL)
    XCTAssertNil(page.songs.first?.allowsOriginalVideoPlayback)
    let playlist = InnertubeParser.detail(root, browseId: "VL_test")
    XCTAssertEqual(playlist.songs.first?.allowsOriginalVideoPlayback, true)
    XCTAssertNil(
      playlist.songs.first?.thumbnailURL,
      "A playlist collage is not the cover of its constituent recordings")

    let continuation = JSON.object([
      "continuationContents": .object([
        "musicShelfContinuation": .object([
          "contents": root["contents"]!
        ])
      ])
    ])
    XCTAssertEqual(
      InnertubeParser.detailContinuation(continuation, page: page).songs.first?.thumbnailURL,
      page.thumbnailURL)
    XCTAssertNil(
      InnertubeParser.detailContinuation(continuation, page: playlist).songs.first?.thumbnailURL)
    XCTAssertEqual(InnertubeParser.detailContinuation(continuation, page: playlist).songs.first?.allowsOriginalVideoPlayback, true)
    XCTAssertNil(InnertubeParser.detailContinuation(continuation, page: page).songs.first?.allowsOriginalVideoPlayback)
  }

  @MainActor
  func testLyricsBackdropUsesTheWholeCanvasWhenTheAlbumSleeveIsMissing() throws {
    let app = AppModel()
    app.settings.reduceBlur = true
    let image = UIGraphicsImageRenderer(size: CGSize(width: 32, height: 32)).image { context in
      UIColor.red.setFill()
      context.fill(CGRect(x: 0, y: 0, width: 32, height: 32))
    }
    let renderer = ImageRenderer(
      content:
        Backdrop(url: nil, canvasFrame: image, fullArtwork: true, seamFraction: 0.53)
        .frame(width: 100, height: 200).environment(app))
    let output = try XCTUnwrap(renderer.uiImage?.cgImage)
    var bytes = [UInt8](repeating: 0, count: 100 * 200 * 4)
    let context = try XCTUnwrap(
      CGContext(
        data: &bytes, width: 100, height: 200,
        bitsPerComponent: 8, bytesPerRow: 400, space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    context.draw(output, in: CGRect(x: 0, y: 0, width: 100, height: 200))
    for y in [20, 100, 106, 180] {
      let offset = (y * 100 + 50) * 4
      XCTAssertGreaterThan(
        Int(bytes[offset]), Int(bytes[offset + 1]) + 50,
        "The canvas must fill both sides of the old seam when no sleeve URL exists")
    }
  }

  @MainActor
  func testSpeedPitchAndEffectsAreAppliedToNativeEngine() async throws {
    let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    let url = documents.appendingPathComponent("bitchplay-speed-test.caf")
    defer { try? FileManager.default.removeItem(at: url) }
    let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 2)!
    let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 44_100 * 5)!
    buffer.frameLength = buffer.frameCapacity
    let output = try AVAudioFile(forWriting: url, settings: format.settings)
    try output.write(from: buffer)

    let player = PlayerModel()
    player.speed = 2
    player.pitch = 3
    player.effects = ["bass"]
    XCTAssertEqual(player.appliedPlaybackRate, 2, accuracy: 0.01)
    XCTAssertEqual(player.appliedPitchCents, 300, accuracy: 0.1)
    XCTAssertEqual(player.appliedAndroidEffects, ["bass"])
    player.effects.insert("nightcore")
    XCTAssertEqual(player.appliedPlaybackRate, 2.5, accuracy: 0.01)
    XCTAssertEqual(player.appliedPitchCents, 700, accuracy: 0.1)
    player.effects.remove("nightcore")
    player.effects.insert("monster")
    XCTAssertEqual(player.appliedPitchCents, 300, accuracy: 0.1)
    player.effects.remove("monster")
    let song = Song(
      videoId: "local-speed", title: "Speed", artist: "Test", thumbnailURL: nil,
      durationText: "5:00", albumName: nil, albumBrowseId: nil, artistBrowseId: nil,
      localFile: url.lastPathComponent)
    player.play(song, context: [song])
    try await Task.sleep(for: .seconds(1))
    XCTAssertGreaterThan(player.position, 0.05, "native engine playback position did not advance")
    player.resetSound()
    player.stop()
  }
}

private actor RetryDownloadTransport {
  let output: URL
  private var attempts = 0
  init(output: URL) { self.output = output }
  func download() throws -> URL {
    attempts += 1
    if attempts == 1 { throw URLError(.timedOut) }
    return output
  }
  func count() -> Int { attempts }
}

private actor LyricsSourceCalls {
  private var sources: [LyricsSource] = []
  func started(_ source: LyricsSource) { sources.append(source) }
  func values() -> [LyricsSource] { sources }
}

private actor ControlledCanvasLookup {
  private var pending: [String: CheckedContinuation<CanvasArtwork?, Never>] = [:]
  func load(_ id: String) async -> CanvasArtwork? {
    await withCheckedContinuation { pending[id] = $0 }
  }
  func hasRequest(_ id: String) -> Bool { pending[id] != nil }
  func finish(_ id: String, result: CanvasArtwork?) {
    pending.removeValue(forKey: id)?.resume(returning: result)
  }
  func finishAll() {
    let requests = Array(pending.values)
    pending.removeAll()
    for request in requests { request.resume(returning: nil) }
  }
}

private actor BatchDownloadProbe {
  private var started: [String] = []
  private var active = 0
  private var peak = 0
  func begin(_ id: String) {
    started.append(id)
    active += 1
    peak = max(peak, active)
  }
  func end() { active -= 1 }
  func snapshot() -> (started: [String], active: Int, peak: Int) { (started, active, peak) }
}

private actor AccountPlaylistCallLog {
  var values: [String] = []
  func record(_ value: String) { values.append(value) }
}

private actor CatalogueRequestProbe {
  var requests: [URLRequest] = []
  func record(_ request: URLRequest) { requests.append(request) }
}

private actor DeferredAccountProfiles {
  private var count = 0
  private var pending: [Int: CheckedContinuation<YouTubeAccount, Never>] = [:]
  func load(started: @Sendable (Int) -> Void) async -> YouTubeAccount {
    count += 1
    let index = count
    return await withCheckedContinuation { continuation in
      pending[index] = continuation
      started(index)
    }
  }
  func finish(_ index: Int, profile: YouTubeAccount) { pending.removeValue(forKey: index)?.resume(returning: profile) }
}

private actor OfflineLyricsProbe {
  private var requested: [LyricsSource] = []
  private var active = 0
  private var peak = 0
  private(set) var downloads: [String] = []
  func recordDownload(_ id: String) { downloads.append(id) }
  func rows(_ source: LyricsSource) async -> [BitchPlay.LyricLine] {
    requested.append(source); active += 1; peak = max(peak, active)
    defer { active -= 1 }
    try? await Task.sleep(for: .milliseconds(15))
    guard [.better, .lrc, .genius].contains(source) else { return [] }
    let word = LyricWord(start: 1.25, end: 3.75, text: "Oh",
      syllables: [LyricSyllable(start: 1.25, end: 3.75, startCharacter: 0, endCharacter: 2)])
    return [LyricLine(time: 1.25, text: "Oh", words: [word],
      background: LyricVocal(time: 2.1, text: "(Oh)", words: [LyricWord(start: 2.1, end: 3.9, text: "(Oh)")]),
      alignedEnd: true, sungUntil: 4)]
  }
  func snapshot() -> (requested: [LyricsSource], peak: Int) { (requested, peak) }
}

private actor DownloadRecordingProbe {
  private(set) var events: [String] = []
  func record(_ value: String) { events.append(value) }
}

private actor AccountSongSyncFixture {
  private var ids = Set<String>()
  private(set) var writes: [String] = []
  func write(_ id: String, saved: Bool) {
    writes.append(id + ":" + String(saved))
    if saved { ids.insert(id) } else { ids.remove(id) }
  }
  func library() -> MusicLibrary {
    MusicLibrary(accountSongs: ids.sorted().map { Song(videoId: $0, title: "Imported", artist: "Artist") }, favorites: [])
  }
}

private actor AccountPlaylistSyncFixture {
  private var lists: [String: (String, [Song])] = [:]
  private(set) var creations = 0
  private var failCreation = false
  func failFirstCreationResponse() { failCreation = true }
  func externalEdit(_ id: String, title: String, songs: [Song]) { lists[id] = (title, entries(songs)) }
  private func entries(_ songs: [Song]) -> [Song] {
    songs.enumerated().map { index, song in
      var copy = song
      copy.playlistEntryID = "entry-" + String(index) + "-" + song.id
      return copy
    }
  }
  private func list() -> [AccountPlaylist] {
    lists.keys.sorted().map { AccountPlaylist(id: $0, title: lists[$0]!.0, subtitle: "", thumbnailURL: nil) }
  }
  private func create(_ title: String, songs: [Song]) throws -> String {
    creations += 1
    let id = "remote-" + String(creations)
    lists[id] = (title, entries(songs))
    if failCreation { failCreation = false; throw URLError(.networkConnectionLost) }
    return id
  }
  private func contents(_ id: String) -> [Song] { lists[id]?.1 ?? [] }
  private func add(_ songs: [Song], id: String) {
    guard var row = lists[id] else { return }
    row.1 = entries(row.1 + songs)
    lists[id] = row
  }
  private func remove(_ song: Song, id: String) {
    lists[id]?.1.removeAll { $0.playlistEntryID == song.playlistEntryID }
  }
  private func rename(_ id: String, title: String) { lists[id]?.0 = title }
  private func delete(_ id: String) { lists[id] = nil }
  private func reorder(_ songs: [Song], id: String) { lists[id]?.1 = songs }
  func operations() -> AccountPlaylistOperations {
    var operations = AccountPlaylistOperations(list: { await self.list() },
      create: { try await self.create($0, songs: $1) }, add: { await self.add($0, id: $1) },
      ownership: { _ in true }, rename: { await self.rename($0, title: $1) }, delete: { await self.delete($0) })
    operations.contents = { await self.contents($0) }
    operations.remove = { await self.remove($0, id: $1) }
    operations.reorder = { await self.reorder($0, id: $1) }
    return operations
  }
}

@MainActor private final class TabletLoginFixtureWebView: WKWebView {
  var onLoad: ((URLRequest) -> WKNavigation?)?
  override var traitCollection: UITraitCollection { UITraitCollection(userInterfaceIdiom: .pad) }
  override func load(_ request: URLRequest) -> WKNavigation? {
    if let onLoad { return onLoad(request) }
    return super.load(request)
  }
}
