import XCTest
import UIKit
import SwiftUI
@testable import BitchPlay

@MainActor final class LibraryTransferTests: XCTestCase {
  func testImportedDownloadedTrackMatchesMotionArtworkWithAnAppleReleaseSuffix() async throws {
    let bundle = Bundle(for: Self.self)
    let audio = try XCTUnwrap(bundle.url(forResource: "tagged", withExtension: "m4a", subdirectory: "Fixtures/LocalAudio"))
    let clip = try XCTUnwrap(bundle.url(forResource: "loop-test", withExtension: "mp4", subdirectory: "Fixtures/Canvas"))
    let url = state()
    let id = "canvas-library-" + UUID().uuidString
    let restoredSong = Song(videoId: id, title: "Machine", artist: "colby!", albumName: "Machine")
    var library = MusicLibrary()
    library.add(restoredSong)
    let archive = LibraryTransferArchive(library: library)
    let app = AppModel(stateURL: url, scrobblePreferences: nil, networkMetered: { false },
      cacheArtwork: { _ in nil }, downloadAudio: { _, _ in
        let temporary = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".m4a")
        try FileManager.default.copyItem(at: audio, to: temporary)
        return temporary
      }, automaticallySyncLocalLibrary: false, sessionIsSignedIn: { false })
    defer {
      for record in app.downloads { app.removeDownload(record) }
      try? FileManager.default.removeItem(at: url)
    }
    let plan = try await LibraryImportPlan.prepare(archive.encoded())
    try app.importLibrary(plan)
    let imported = try XCTUnwrap(app.musicLibrary.songs.first?.song)
    XCTAssertEqual(imported.id, id)
    XCTAssertTrue(app.libraryDownload.start(app: app, useSystemTask: false))
    await app.libraryDownload.waitForCompletion()
    XCTAssertEqual(app.libraryDownload.completed, 1)
    XCTAssertTrue(app.libraryDownload.failures.isEmpty)
    let record = try XCTUnwrap(app.downloads.first)
    XCTAssertTrue(FileManager.default.fileExists(atPath: record.fileURL.path))

    let player = PlayerModel(scrobblePreferences: nil, hapticsPreferences: nil, soundPreferences: nil)
    player.volume = 0
    player.autoplay = false
    defer { player.stop() }
    player.play(record.offlineSong, context: [record.offlineSong])
    for _ in 0..<100 where player.loadState != .ready { try await Task.sleep(for: .milliseconds(10)) }
    XCTAssertEqual(player.loadState, .ready, player.playbackDiagnostics)
    let track = try XCTUnwrap(player.current)
    XCTAssertEqual(track.artworkRecordingKey, imported.artworkRecordingKey)

    let artwork = CanvasArtwork(url: clip, title: "Machine", artist: "colby!", album: "Machine - Single")
    XCTAssertTrue(artwork.matches(track))
    XCTAssertFalse(CanvasArtwork(url: clip, title: "Machine", artist: "Someone Else", album: "Machine - Single").matches(track))
    XCTAssertFalse(CanvasArtwork(url: clip, title: "Machine", artist: "colby!", album: "Machine (Deluxe) - Single").matches(track))
    XCTAssertFalse(AppleCanvasSource.sameReleaseName("Machine - EP", "Machine - Single"))

    app.settings.animatedCanvas = true
    var rendered = false
    func view(connected: Bool) -> some View {
      DynamicArtwork(song: track, size: 96, radius: 8, onRenderedChanged: { rendered = $0 },
        networkMetered: { false }, networkAvailable: { connected },
        loadCanvas: { artwork.matches($0) ? artwork : nil }).environment(app)
    }
    let previous = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
      .flatMap(\.windows).first(where: \.isKeyWindow)
    let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 96, height: 96))
    let host = UIHostingController(rootView: view(connected: false))
    window.rootViewController = host
    window.makeKeyAndVisible()
    defer { window.isHidden = true; previous?.makeKeyAndVisible() }
    try await Task.sleep(for: .milliseconds(150))
    XCTAssertFalse(rendered)
    host.rootView = view(connected: true)
    for _ in 0..<200 where !rendered { try await Task.sleep(for: .milliseconds(10)) }
    XCTAssertTrue(rendered, "Returning online must load the video artwork without changing tracks")
    host.rootView = view(connected: false)
    try await Task.sleep(for: .milliseconds(150))
    XCTAssertTrue(rendered, "A loaded canvas should survive a network transition")

  }

  func testFavoritePassageArchiveRoundTripAndValidation() throws {
    let passage = FavoritePassage(start: 12.5, end: 43.25)
    let archive = LibraryTransferArchive(library: MusicLibrary(), favoritePassages: ["track": passage])
    let decoded = try LibraryTransferArchive.decode(archive.encoded())
    XCTAssertEqual(decoded.favoritePassages?["track"], passage)
    XCTAssertEqual(passage.bounds(duration: 30), 12.5...30)
    XCTAssertNil(FavoritePassage(start: -1, end: 5).bounds(duration: 10))
    XCTAssertNil(FavoritePassage(start: 2, end: 1).bounds(duration: 10))
    XCTAssertNil(FavoritePassage(start: 2, end: 5, enabled: false).bounds(duration: 10))
    let oldArchive = try LibraryTransferArchive.decode(LibraryTransferArchive(library: MusicLibrary()).encoded())
    XCTAssertNil(oldArchive.favoritePassages)
  }

  func testFavoritePassagesPersistAndImportWithoutReplacingOtherPreferences() throws {
    let url = state()
    defer { try? FileManager.default.removeItem(at: url) }
    let app = AppModel(stateURL: url, scrobblePreferences: nil)
    let incoming = FavoritePassage(start: 15, end: 30, enabled: false)
    app.settings.favoritePassages = ["existing": FavoritePassage(start: 1, end: 3)]
    let archive = LibraryTransferArchive(library: MusicLibrary(), favoritePassages: ["imported": incoming])
    try app.importLibrary(LibraryImportPlan(archive: archive, matches: []))
    let restored = AppModel(stateURL: url, scrobblePreferences: nil)
    XCTAssertEqual(restored.settings.favoritePassages?["imported"], incoming)
    XCTAssertNotNil(restored.settings.favoritePassages?["existing"])
    XCTAssertEqual(restored.exportLibrary().favoritePassages?["imported"], incoming)
    restored.settings.favoritePassages?.removeValue(forKey: "imported")
    restored.save()
    let removed = AppModel(stateURL: url, scrobblePreferences: nil)
    XCTAssertNil(removed.settings.favoritePassages?["imported"])
    XCTAssertNotNil(removed.settings.favoritePassages?["existing"])
  }

  func testDownloadedYouTubeSongsRemainSyncEligibleButPersonalFilesDoNot() {
    var downloaded = song("youtube-recording")
    downloaded.localFile = "Downloads/youtube-recording.m4a"
    XCTAssertTrue(downloaded.isAccountSyncEligible)
    var personal = song("local:personal")
    personal.localFile = "LocalMusic/personal.m4a"
    XCTAssertFalse(personal.isAccountSyncEligible)
    personal = song("legacy-personal")
    personal.localFile = "personal.m4a"
    XCTAssertFalse(personal.isAccountSyncEligible)
    XCTAssertTrue(song("youtube-recording").isYouTube)
  }

  func testLibraryDownloadPlanIncludesPlaylistOnlySongsAndSkipsLocalFiles() {
    let first = song("first"), playlistOnly = song("playlist-only")
    var local = song("local:upload"); local.localFile = "LocalMusic/upload.m4a"
    var saved = song("saved"); saved.localFile = "Downloads/saved.m4a"
    let plan = LibraryDownloadOperation.prepare([[first, local], [first, playlistOnly, saved]])
    XCTAssertEqual(plan.map(\.id), [first.id, playlistOnly.id, saved.id])
    XCTAssertTrue(plan.allSatisfy { !$0.isLocal })
  }

  func testAccountOnlyLibraryDownloadsVisibleSongsWithoutChangingLocalLibrary() async throws {
    let probe = LibraryDownloadProbe()
    let url = state()
    let app = AppModel(stateURL: url, scrobblePreferences: nil, networkMetered: { false },
      cacheArtwork: { _ in nil }, downloadAudio: { song, _ in try await probe.download(song.id) },
      automaticallySyncLocalLibrary: false, sessionIsSignedIn: { true })
    defer { for record in app.downloads { app.removeDownload(record) }; try? FileManager.default.removeItem(at: url) }
    let songs = [song("account-library-one"), song("account-library-two")]
    for track in songs { app.accountLibrary.add(track) }
    XCTAssertTrue(app.musicLibrary.songs.isEmpty)
    XCTAssertEqual(app.browsingMusicLibrary.songs.count, 2)
    XCTAssertTrue(app.libraryDownload.start(app: app, useSystemTask: false))
    await app.libraryDownload.waitForCompletion()
    XCTAssertEqual(app.libraryDownload.total, 2)
    XCTAssertEqual(app.libraryDownload.completed, 2)
    XCTAssertTrue(app.libraryDownload.failures.isEmpty)
    let requested = await probe.snapshot().started
    XCTAssertEqual(Set(requested), Set(songs.map(\.id)))
    XCTAssertTrue(app.musicLibrary.songs.isEmpty)
  }

  func testLibraryDownloadUsesFourWorkersDeduplicatesAndKeepsExistingFiles() async throws {
    let probe = LibraryDownloadProbe()
    let url = state()
    let app = downloadModel(url, probe: probe)
    defer { for record in app.downloads { app.removeDownload(record) }; try? FileManager.default.removeItem(at: url) }
    let songs = (0..<12).map { song("library-download-\($0)") }
    XCTAssertTrue(app.download(songs[0]))
    for _ in 0..<100 where app.downloadStates[songs[0].id] != .complete {
      try await Task.sleep(for: .milliseconds(10))
    }
    let existing = try XCTUnwrap(app.downloads.first).fileURL
    for track in songs.prefix(8) { app.addToMusicLibrary(track) }
    app.createPlaylist(named: "Playlist only", songs: [songs[0]] + Array(songs.suffix(5)))
    XCTAssertTrue(app.libraryDownload.start(app: app, useSystemTask: false))
    XCTAssertFalse(app.libraryDownload.start(app: app, useSystemTask: false))
    await app.libraryDownload.waitForCompletion()
    XCTAssertEqual(app.libraryDownload.status, .finished)
    XCTAssertEqual(app.libraryDownload.total, 12)
    XCTAssertEqual(app.libraryDownload.completed, 12)
    XCTAssertEqual(app.libraryDownload.failed, 0)
    XCTAssertEqual(app.libraryDownload.fraction, 1)
    XCTAssertEqual(app.downloads.count, 12)
    XCTAssertEqual(app.downloads.first { $0.id == songs[0].id }?.fileURL, existing)
    let snapshot = await probe.snapshot()
    XCTAssertEqual(snapshot.started.count, 12)
    XCTAssertEqual(Set(snapshot.started).count, 12)
    XCTAssertEqual(snapshot.peak, 4)
    XCTAssertFalse(app.libraryDownload.systemProgressAvailable)
  }

  func testCancellingLibraryDownloadKeepsIndependentTransferAndAlreadyDownloadedFiles() async throws {
    let probe = LibraryDownloadProbe(delay: .milliseconds(300))
    let url = state()
    let app = downloadModel(url, probe: probe)
    defer { for record in app.downloads { app.removeDownload(record) }; try? FileManager.default.removeItem(at: url) }
    let independent = song("independent-download")
    XCTAssertTrue(app.download(independent))
    for index in 0..<20 { app.addToMusicLibrary(song("cancel-library-\(index)")) }
    app.libraryDownload.start(app: app, useSystemTask: false)
    for _ in 0..<100 {
      if await probe.snapshot().started.count >= 4 { break }
      try await Task.sleep(for: .milliseconds(5))
    }
    app.libraryDownload.cancel()
    await app.libraryDownload.waitForCompletion()
    for _ in 0..<100 where app.downloadStates[independent.id] != .complete {
      try await Task.sleep(for: .milliseconds(10))
    }
    XCTAssertEqual(app.libraryDownload.status, .cancelled)
    XCTAssertEqual(app.downloadStates[independent.id], .complete)
    XCTAssertTrue(app.downloads.allSatisfy { $0.id == independent.id })
    let snapshot = await probe.snapshot()
    XCTAssertLessThanOrEqual(snapshot.started.count, 4)
    XCTAssertLessThan(app.libraryDownload.percentage, 100)
  }

  func testLibraryDownloadRespectsWiFiPolicyAndCanRetryFailedItems() async throws {
    let probe = LibraryDownloadProbe()
    let url = state()
    var metered = true
    let app = AppModel(stateURL: url, scrobblePreferences: nil, networkMetered: { metered },
      cacheArtwork: { _ in nil }, downloadAudio: { song, _ in try await probe.download(song.id) },
      sessionIsSignedIn: { false })
    defer { for record in app.downloads { app.removeDownload(record) }; try? FileManager.default.removeItem(at: url) }
    for index in 0..<3 { app.addToMusicLibrary(song("wifi-library-\(index)")) }
    app.libraryDownload.start(app: app, useSystemTask: false)
    await app.libraryDownload.waitForCompletion()
    XCTAssertEqual(app.libraryDownload.failed, 3)
    XCTAssertEqual(app.libraryDownload.completed, 0)
    let refused = await probe.snapshot()
    XCTAssertTrue(refused.started.isEmpty)
    metered = false
    app.libraryDownload.start(app: app, useSystemTask: false)
    await app.libraryDownload.waitForCompletion()
    XCTAssertEqual(app.libraryDownload.completed, 3)
    XCTAssertEqual(app.libraryDownload.failed, 0)
  }

  func testRetryLibraryFailuresKeepsTheirTitlesAndNeverRequestsSuccessfulOrNewSongs() async throws {
    let probe = LibraryDownloadProbe(failOnce: ["retry-library-1", "retry-library-3"])
    let url = state(), songs = (0..<5).map { song("retry-library-\($0)") }
    let app = downloadModel(url, probe: probe)
    defer { for record in app.downloads { app.removeDownload(record) }; try? FileManager.default.removeItem(at: url) }
    for track in songs { app.addToMusicLibrary(track) }
    app.libraryDownload.start(app: app, useSystemTask: false)
    await app.libraryDownload.waitForCompletion()
    XCTAssertEqual(Set(app.libraryDownload.failures.map(\.id)), [songs[1].id, songs[3].id])
    XCTAssertTrue(app.libraryDownload.failures.allSatisfy { $0.song.title == "Title " + $0.id && !$0.message.isEmpty })
    let files = Dictionary(uniqueKeysWithValues: app.downloads.map { ($0.id, $0.fileURL) })
    app.addToMusicLibrary(song("added-after-failure"))
    XCTAssertTrue(app.libraryDownload.retryFailed(app: app, useSystemTask: false))
    await app.libraryDownload.waitForCompletion()
    XCTAssertEqual(app.libraryDownload.total, 2)
    XCTAssertEqual(app.libraryDownload.completed, 2)
    XCTAssertTrue(app.libraryDownload.failures.isEmpty)
    let requests = await probe.snapshot().started
    XCTAssertEqual(requests.count, 7)
    XCTAssertFalse(requests.contains("added-after-failure"))
    for (id, file) in files { XCTAssertEqual(app.downloads.first { $0.id == id }?.fileURL, file) }
  }

  private func downloadModel(_ url: URL, probe: LibraryDownloadProbe) -> AppModel {
    AppModel(stateURL: url, scrobblePreferences: nil, networkMetered: { false },
      cacheArtwork: { _ in nil }, downloadAudio: { song, _ in try await probe.download(song.id) },
      sessionIsSignedIn: { false })
  }
  func testLargeLibraryRenderingPerformanceAudit() async throws {
    guard let path = ProcessInfo.processInfo.environment["BITCHPLAY_TEST_LIBRARY_FILE"] else {
      throw XCTSkip("Set BITCHPLAY_TEST_LIBRARY_FILE to run this test")
    }
    let fixture = URL(fileURLWithPath: path)
    guard FileManager.default.fileExists(atPath: fixture.path) else { throw XCTSkip("Private performance fixture unavailable") }
    let data = try Data(contentsOf: fixture)
    let archive = try LibraryTransferArchive.decode(data)
    let plan = try await LibraryImportPlan.prepare(data)
    let url = state(); defer { try? FileManager.default.removeItem(at: url) }
    let app = model(url)
    let begin = ContinuousClock.now
    try app.importLibrary(plan)
    print("LIBRARY_PERF import_ms=\(begin.duration(to: .now).auditMilliseconds)")
    let preferences = LibrarySongPreferences()
    let sorting = ContinuousClock.now
    var total = 0
    for _ in 0..<50 {
      total += preferences.selectSongs(app.browsingMusicLibrary.songs, query: "", favorites: [], downloads: []).count
    }
    print("LIBRARY_PERF fifty_row_contexts_ms=\(sorting.duration(to: .now).auditMilliseconds) count=\(total)")
    let sharedStart = ContinuousClock.now
    let shared = preferences.selectSongs(app.browsingMusicLibrary.songs, query: "", favorites: [], downloads: [])
    for _ in 0..<50 { total += shared.count }
    print("LIBRARY_PERF shared_row_context_ms=\(sharedStart.duration(to: .now).auditMilliseconds)")
    let collections = ContinuousClock.now
    for album in app.browsingMusicLibrary.albums.prefix(50) {
      total += app.browsingLibrarySnapshot.collectionsByID[album.id]?.songIDs.count ?? 0
    }
    print("LIBRARY_PERF fifty_collection_lookups_ms=\(collections.duration(to: .now).auditMilliseconds)")
    XCTAssertEqual(app.musicLibrary.songs.count, archive.library?.songs.count ?? 0)
    XCTAssertEqual(app.playlists.count, archive.playlists?.count ?? 0)
  }

  func testLibraryProjectionInvalidatesOnlyWhenItsLibraryOrLocalSongsChange() {
    let url = state(); defer { try? FileManager.default.removeItem(at: url) }
    let app = model(url)
    XCTAssertTrue(app.browsingLibrarySnapshot.albums.isEmpty)
    app.musicLibrary.add(song("one"))
    XCTAssertEqual(app.browsingLibrarySnapshot.library.songs.map(\.id), ["one"])
    XCTAssertTrue(app.librarySnapshot(importsOnly: true).library.songs.isEmpty)
    app.localSongs.append(song("local:two"))
    XCTAssertEqual(Set(app.browsingLibrarySnapshot.songsByID.keys), ["one", "local:two"])
    XCTAssertEqual(app.librarySnapshot(importsOnly: true).library.songs.map(\.id), ["local:two"])
    app.musicLibrary.removeSong("one")
    XCTAssertEqual(app.browsingLibrarySnapshot.library.songs.map(\.id), ["local:two"])
  }

  func testLargeImportAndSaveBurstsKeepTheMainActorResponsiveAndTheLastState() async throws {
    guard let path = ProcessInfo.processInfo.environment["BITCHPLAY_TEST_LIBRARY_FILE"] else {
      throw XCTSkip("Set BITCHPLAY_TEST_LIBRARY_FILE to run this test")
    }
    let fixture = URL(fileURLWithPath: path)
    guard FileManager.default.fileExists(atPath: fixture.path) else { throw XCTSkip("Private performance fixture unavailable") }
    var json = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: fixture)) as? [String: Any])
    var library = try XCTUnwrap(json["library"] as? [String: Any])
    let records = try XCTUnwrap(library["songs"] as? [[String: Any]])
    library["songs"] = (0..<12).flatMap { batch in records.map { original -> [String: Any] in
      guard batch > 0 else { return original }
      var record = original, song = original["song"] as! [String: Any]
      song["videoId"] = "batch-\(batch)-" + (song["videoId"] as! String)
      record["song"] = song; record["collectionIDs"] = []
      return record
    } }
    json["library"] = library
    let data = try JSONSerialization.data(withJSONObject: json)
    let url = state(); defer { try? FileManager.default.removeItem(at: url) }
    let app = model(url)
    var gaps: [Double] = []
    let heartbeat = Task { @MainActor in
      var last = ContinuousClock.now
      while !Task.isCancelled {
        do { try await Task.sleep(for: .milliseconds(5)) } catch { return }
        let now = ContinuousClock.now
        gaps.append(last.duration(to: now).auditMilliseconds); last = now
      }
    }
    await Task.yield()
    try app.libraryImport.start(data: data, app: app, useSystemTask: false)
    await app.libraryImport.waitForCompletion()
    try await Task.sleep(for: .milliseconds(15))
    heartbeat.cancel(); await heartbeat.value
    XCTAssertEqual(app.libraryImport.status, .finished)
    XCTAssertEqual(app.musicLibrary.songs.count, records.count * 12)
    print("LIBRARY_PERF large_import_tracks=\(app.musicLibrary.songs.count) main_actor_max_gap_ms=\(gaps.max() ?? 0)")
    XCTAssertGreaterThan(gaps.count, 4)
    XCTAssertLessThan(gaps.max() ?? 1000, 100)
    let saving = ContinuousClock.now
    for index in 0..<200 { app.settings.lyricsOffsetMs = index; app.save() }
    print("LIBRARY_PERF two_hundred_saves_enqueue_ms=\(saving.duration(to: .now).auditMilliseconds)")
    let restored = model(url)
    XCTAssertEqual(restored.settings.lyricsOffsetMs, 199)
    XCTAssertEqual(restored.musicLibrary.songs.count, records.count * 12)
  }

  func testRowArtworkIsDecodedAtItsDisplayResolution() async throws {
    let format = UIGraphicsImageRendererFormat(); format.scale = 1
    let data = UIGraphicsImageRenderer(size: CGSize(width: 1200, height: 1200), format: format).jpegData(withCompressionQuality: 0.9) { context in
      UIColor.systemBlue.setFill(); context.fill(CGRect(x: 0, y: 0, width: 1200, height: 1200))
    }
    let store = ArtworkImageStore()
    let image = await store.image(for: URL(string: "https://example.test/large-cover.jpg")!, pixels: 160, load: { _ in data })
    let cg = try XCTUnwrap(image?.cgImage)
    print("LIBRARY_PERF row_artwork_width=\(cg.width) decoded_bytes=\(cg.bytesPerRow * cg.height)")
    XCTAssertLessThanOrEqual(max(cg.width, cg.height), 160)
    XCTAssertLessThanOrEqual(cg.bytesPerRow * cg.height, 160 * 160 * 4)
  }
  func testNativePlaylistBackupKeepsRepeatedTracksAndTheirPositions() async throws {
    let url = state(); defer { try? FileManager.default.removeItem(at: url) }
    let first = song("first"), other = song("other")
    let playlist = UserPlaylist(id: UUID(), name: "Repeated tracks", songs: [first, other, first])
    let archive = LibraryTransferArchive(library: MusicLibrary(), playlists: [playlist])
    let plan = try await LibraryImportPlan.prepare(archive.encoded())
    let app = model(url); try app.importLibrary(plan); try app.importLibrary(plan)
    XCTAssertEqual(model(url).playlists.first?.songs.map(\.id), ["first", "other", "first"])
    XCTAssertEqual(try LibraryTransferArchive.decode(app.exportLibrary().encoded()).playlists?.first?.songs.map(\.id),
      ["first", "other", "first"])
  }
  func testImportOperationReportsCompletionAndCancellationWithoutOwningAView() async throws {
    let url = state(); defer { try? FileManager.default.removeItem(at: url) }
    let app = model(url)
    let tracks = [LibraryCatalogueTrack(id: "apple:1", title: "One", artist: "Artist")]
    let data = try LibraryTransferArchive(source: "appleMusic", catalogueTracks: tracks).encoded()
    try app.libraryImport.start(data: data, app: app, useSystemTask: false, search: { _ in
      [Song(videoId: "real", title: "One", artist: "Artist")]
    })
    await app.libraryImport.waitForCompletion()
    XCTAssertEqual(app.libraryImport.status, .finished)
    XCTAssertEqual(app.libraryImport.percentage, 100)
    XCTAssertEqual(model(url).musicLibrary.songs.map(\.id), ["real"])
    let cancelledURL = state(); defer { try? FileManager.default.removeItem(at: cancelledURL) }
    let cancelled = model(cancelledURL)
    try cancelled.libraryImport.start(data: data, app: cancelled, useSystemTask: false, search: { _ in
      try await Task.sleep(for: .seconds(5))
      return []
    })
    cancelled.libraryImport.cancel()
    XCTAssertThrowsError(try cancelled.libraryImport.start(data: data, app: cancelled, useSystemTask: false))
    await cancelled.libraryImport.waitForCompletion()
    XCTAssertEqual(cancelled.libraryImport.status, .cancelled)
    XCTAssertTrue(model(cancelledURL).musicLibrary.songs.isEmpty)
  }
  func testActualAppleMusicLibraryPreparationWritesItsMatchingAudit() async throws {
    guard ProcessInfo.processInfo.environment["BITCHPLAY_RUN_PRIVATE_LIBRARY_AUDIT"] == "1" else {
      throw XCTSkip("Enable BITCHPLAY_RUN_PRIVATE_LIBRARY_AUDIT for an explicit full catalogue rematch")
    }
    guard let file = Bundle(for: Self.self).url(forResource: "AppleMusic-Library-current", withExtension: "json", subdirectory: "Fixtures") else {
      throw XCTSkip("Actual private export is supplied only for this audit")
    }
    let data = try Data(contentsOf: file)
    let archive = try LibraryTransferArchive.decode(data)
    let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    let cache = CatalogueImportAuditSearch(url: documents.appendingPathComponent("AppleMusic-candidate-cache.json"))
    let plan = try await LibraryImportPlan.prepare(data, search: { try await cache.search($0) }, fallbackSearch: {
      try await cache.searchVideos($0)
    }, progress: { done, count in
      if done % 25 == 0 || done == count { print("Library import audit: \(done)/\(count)") }
    })
    try JSONEncoder().encode(plan.matches).write(to: documents.appendingPathComponent("AppleMusic-import-matches.json"), options: .atomic)
    let url = state(); defer { try? FileManager.default.removeItem(at: url) }
    let app = model(url); try app.importLibrary(plan)
    let prepared = try app.exportLibrary().encoded()
    let decoded = try LibraryTransferArchive.decode(prepared)
    XCTAssertEqual(decoded.playlists?.map { $0.songs.map(\.id) }, app.playlists.map { $0.songs.map(\.id) })
    try prepared.write(to: documents.appendingPathComponent("AppleMusic-resolved-preview.json"), options: .atomic)
    XCTAssertEqual(plan.matches.count, archive.catalogueTracks?.count)
    XCTAssertEqual(app.playlists.count, archive.cataloguePlaylists?.count)
    XCTAssertEqual(app.musicLibrary.albums.first { $0.id.hasPrefix("external-album:") }?.isEntireAlbumRequested, true)
    print("Library import audit result: \(plan.matches.count - plan.unmatched.count) matched, \(plan.unmatched.count) require correction")
  }

  func testCataloguePlaylistsPreserveOrderWithoutAddingPlaylistOnlySongsToTheLibrary() async throws {
    let url = state(); defer { try? FileManager.default.removeItem(at: url) }
    let tracks = [LibraryCatalogueTrack(id: "apple:library", title: "Library", artist: "Artist"),
      LibraryCatalogueTrack(id: "apple:playlist", title: "Playlist only", artist: "Artist", inLibrary: false)]
    let playlist = LibraryCataloguePlaylist(id: UUID(), name: "Imported playlist", trackIDs: ["apple:playlist", "apple:library"])
    let empty = LibraryCataloguePlaylist(id: UUID(), name: "Empty", trackIDs: [])
    let archive = LibraryTransferArchive(source: "appleMusic", catalogueTracks: tracks, cataloguePlaylists: [playlist, empty])
    let plan = try await LibraryImportPlan.prepare(archive.encoded(), search: { query in
      let title = query == "Library Artist" ? "Library" : "Playlist only"
      return [Song(videoId: title, title: title, artist: "Artist")]
    })
    let app = model(url); try app.importLibrary(plan); try app.importLibrary(plan)
    let restored = model(url)
    XCTAssertEqual(restored.musicLibrary.songs.map(\.id), ["Library"])
    XCTAssertEqual(restored.playlists.map(\.name), ["Imported playlist", "Empty"])
    XCTAssertEqual(restored.playlists.first?.songs.map(\.title), ["Playlist only", "Library"])
    XCTAssertEqual(restored.playlists.first?.id, playlist.id)
    XCTAssertTrue(restored.playlists[1].songs.isEmpty)
  }
  func testUpcomingWholeAlbumKeepsItsPlaceWithoutImportingPlaceholderTracks() async throws {
    let url = state(), backupURL = state()
    defer { try? FileManager.default.removeItem(at: url); try? FileManager.default.removeItem(at: backupURL) }
    let album = LibraryCatalogueAlbum(id: "apple-album", title: "Upcoming album", artist: "Various Artists",
      trackIDs: [], catalogueURL: URL(string: "https://music.apple.com/library/albums/example"),
      pendingRelease: true)
    let archive = LibraryTransferArchive(source: "appleMusic", catalogueTracks: [], catalogueAlbums: [album])
    let plan = try await LibraryImportPlan.prepare(archive.encoded(), search: { _ in
      XCTFail("Reserved Track 1 must never be searched or imported"); return []
    })
    let app = model(url)
    try app.importLibrary(plan); try app.importLibrary(plan)
    let restored = model(url)
    XCTAssertTrue(restored.musicLibrary.songs.isEmpty)
    XCTAssertEqual(restored.musicLibrary.albums.count, 1)
    XCTAssertEqual(restored.musicLibrary.albums.first?.title, "Upcoming album")
    XCTAssertTrue(restored.musicLibrary.containsCompleteCollection("external-album:apple-album"))
    let backup = try await LibraryImportPlan.prepare(restored.exportLibrary().encoded())
    let other = model(backupURL); try other.importLibrary(backup)
    XCTAssertEqual(other.musicLibrary.albums.first?.pendingRelease, true)
    other.removeFromMusicLibrary(try XCTUnwrap(other.musicLibrary.albums.first))
    XCTAssertTrue(other.musicLibrary.albums.isEmpty)
  }

  func testWholeExternalAlbumGroupsItsAvailableTracksWithoutInventingPlayableIDs() async throws {
    let url = state(); defer { try? FileManager.default.removeItem(at: url) }
    let tracks = [LibraryCatalogueTrack(id: "apple:1", title: "One", artist: "First artist"),
      LibraryCatalogueTrack(id: "apple:2", title: "Two", artist: "Second artist")]
    let album = LibraryCatalogueAlbum(id: "full", title: "Compilation", artist: "Various Artists",
      trackIDs: tracks.map(\.id), pendingRelease: true)
    let archive = LibraryTransferArchive(source: "appleMusic", catalogueTracks: tracks, catalogueAlbums: [album])
    let plan = try await LibraryImportPlan.prepare(archive.encoded(), search: { query in
      if query == "One First artist" { return [Song(videoId: "youtube1", title: "One", artist: "First artist", albumName: "Compilation")] }
      return [Song(videoId: "youtube2", title: "Two", artist: "Second artist", albumName: "Compilation")]
    })
    let app = model(url); try app.importLibrary(plan)
    XCTAssertEqual(app.musicLibrary.albums.count, 1)
    XCTAssertEqual(app.musicLibrary.albums.first?.songIDs, ["youtube1", "youtube2"])
    XCTAssertTrue(app.musicLibrary.containsCompleteCollection("external-album:full"))
    app.musicLibrary.removeSong("youtube1")
    XCTAssertFalse(app.musicLibrary.containsCompleteCollection("external-album:full"), "Removing a track changes whole-album intent")
  }

  private func model(_ url: URL) -> AppModel {
    AppModel(stateURL: url, scrobblePreferences: nil, sessionIsSignedIn: { false })
  }
  private func song(_ id: String) -> Song {
    Song(videoId: id, title: "Title " + id, artist: "Artist", durationText: "3:00", albumName: "Album")
  }
  private func state() -> URL { FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString) }

  func testExportAndImportRestorePartialAlbumsPlaylistsFavoritesAndPinsWithoutCredentials() async throws {
    let sourceURL = state(), targetURL = state()
    defer { try? FileManager.default.removeItem(at: sourceURL); try? FileManager.default.removeItem(at: targetURL) }
    let source = model(sourceURL)
    let first = song("one"), second = song("two")
    let page = DetailPage(browseId: "album", title: "Album", subtitle: "Artist • 2026", kind: .album,
      songs: [first, second], sections: [])
    source.musicLibrary.add(page, songs: page.songs)
    source.musicLibrary.removeSong(second.id)
    source.musicLibrary.setFavorite(true, song: first)
    source.musicLibrary.setArtistFavorite(true, id: "browse:artist", profile:
      BrowseItem(browseId: "artist", title: "Artist", subtitle: "", kind: .artist))
    source.musicLibrary.setCollectionFavorite(true, id: "browse:album")
    XCTAssertTrue(source.toggleLibraryAlbumPin("browse:album"))
    source.setLibraryAlbumPinAction(.shuffle, id: "browse:album")
    source.createPlaylist(named: "My playlist", songs: [first, second])
    let playlist = try XCTUnwrap(source.playlists.first)
    let pin = LibraryPlaylistEntry.localID(playlist.id)
    XCTAssertTrue(source.togglePinnedPlaylist(pin))
    source.setPinnedPlaylistAction(.play, id: pin)
    source.settings.listenBrainzToken = "DO-NOT-EXPORT-THIS"
    let data = try source.exportLibrary().encoded()
    XCTAssertFalse(String(decoding: data, as: UTF8.self).contains("DO-NOT-EXPORT-THIS"))
    let plan = try await LibraryImportPlan.prepare(data, search: { _ in XCTFail("Native restore must not search"); return [] })
    let target = model(targetURL)
    try target.importLibrary(plan)
    let restored = model(targetURL)
    XCTAssertEqual(restored.musicLibrary.songs.map(\.id), [first.id])
    XCTAssertEqual(restored.musicLibrary.collections.first?.catalogueSongIDs, [first.id, second.id])
    XCTAssertFalse(restored.musicLibrary.containsCompleteCollection("browse:album"))
    XCTAssertEqual(restored.playlists.map(\.id), source.playlists.map(\.id))
    XCTAssertEqual(restored.playlists.map(\.name), source.playlists.map(\.name))
    XCTAssertEqual(restored.playlists.map(\.songs), source.playlists.map(\.songs))
    XCTAssertEqual(try XCTUnwrap(restored.playlists.first?.addedAt).timeIntervalSince1970,
      try XCTUnwrap(source.playlists.first?.addedAt).timeIntervalSince1970, accuracy: 0.000001)
    XCTAssertTrue(restored.musicLibrary.isFavorite(first.id))
    XCTAssertEqual(restored.musicLibrary.favoriteArtistProfiles?["browse:artist"]?.title, "Artist")
    XCTAssertEqual(restored.musicLibrary.favoriteCollectionIDs, ["browse:album"])
    XCTAssertEqual(restored.pinnedLibraryItems.map(\.id), source.pinnedLibraryItems.map(\.id))
    XCTAssertEqual(restored.pinnedLibraryItems.map(\.action), [.shuffle, .play])
    XCTAssertNotEqual(restored.settings.listenBrainzToken, "DO-NOT-EXPORT-THIS")
  }

  func testMergeIsIdempotentAndKeepsCurrentTitlesFavoritesPlaylistsAndUnrelatedSongs() async throws {
    let a = state(), b = state()
    defer { try? FileManager.default.removeItem(at: a); try? FileManager.default.removeItem(at: b) }
    let source = model(a), target = model(b)
    source.addToMusicLibrary(song("shared"))
    source.musicLibrary.setFavorite(true, song: song("shared"))
    source.addToMusicLibrary(song("new"))
    source.createPlaylist(named: "Original", songs: [song("shared"), song("new")])
    var current = song("shared"); current.title = "My current title"
    target.addToMusicLibrary(current)
    target.musicLibrary.setFavorite(false, song: current)
    target.addToMusicLibrary(song("unrelated"))
    var playlist = try XCTUnwrap(source.playlists.first)
    playlist.name = "Renamed here"; playlist.songs = [song("unrelated"), current]
    target.playlists = [playlist]
    let plan = try await LibraryImportPlan.prepare(source.exportLibrary().encoded())
    try target.importLibrary(plan)
    let once = target.musicLibrary
    let oncePlaylists = target.playlists
    try target.importLibrary(plan)
    XCTAssertEqual(target.musicLibrary, once)
    XCTAssertEqual(target.playlists, oncePlaylists)
    let restored = model(b)
    XCTAssertEqual(Set(restored.musicLibrary.songs.map(\.id)), ["shared", "unrelated", "new"])
    XCTAssertEqual(restored.musicLibrary.songs.first { $0.id == "shared" }?.song.title, "My current title")
    XCTAssertFalse(restored.musicLibrary.isFavorite("shared"))
    XCTAssertEqual(restored.playlists.count, 1)
    XCTAssertEqual(restored.playlists.first?.name, "Renamed here")
    XCTAssertEqual(restored.playlists.first?.songs.map(\.id), ["unrelated", "shared", "new"])
  }

  func testLocalAudioAndPrivateArtworkPathsAreOmittedButDownloadsStayStreamable() async throws {
    let url = state(); defer { try? FileManager.default.removeItem(at: url) }
    let app = model(url)
    var local = song("local:one"); local.localFile = "private-audio.caf"
    local.thumbnailURL = URL(fileURLWithPath: "/private/private-cover.jpg")
    app.localSongs = [local]; app.addToMusicLibrary(local)
    var downloaded = song("network"); downloaded.localFile = "Downloads/network.m4a"
    downloaded.thumbnailURL = local.thumbnailURL
    downloaded.queueEntryID = UUID(); downloaded.queueTier = .user
    app.addToMusicLibrary(downloaded)
    app.createPlaylist(named: "Mixed", songs: [local, downloaded],
      appearance: PlaylistAppearance(description: "Keep me", artworkFile: "private-custom.jpg", style: 1))
    let data = try app.exportLibrary().encoded()
    let text = String(decoding: data, as: UTF8.self)
    XCTAssertFalse(text.contains("private-")); XCTAssertFalse(text.contains("Downloads/"))
    let plan = try await LibraryImportPlan.prepare(data)
    XCTAssertEqual(plan.archive.omittedLocalTracks, 1)
    XCTAssertEqual(plan.songs.map(\.id), ["network"])
    XCTAssertNil(plan.songs.first?.localFile); XCTAssertNil(plan.songs.first?.thumbnailURL)
    XCTAssertNil(plan.songs.first?.queueEntryID)
    XCTAssertEqual(plan.archive.playlists?.first?.appearance?.description, "Keep me")
    XCTAssertNil(plan.archive.playlists?.first?.appearance?.artworkFile)
  }

  func testUnsupportedMalformedOversizedAndDuplicateFilesAreRejected() throws {
    XCTAssertThrowsError(try LibraryTransferArchive.decode(Data("{}".utf8)))
    XCTAssertThrowsError(try LibraryTransferArchive.decode(Data(repeating: 0, count: LibraryTransferArchive.maximumBytes + 1)))
    var archive = LibraryTransferArchive(library: MusicLibrary())
    archive.version = 2
    XCTAssertThrowsError(try LibraryTransferArchive.decode(archive.encoded()))
    archive.version = 1; archive.format = "someone-elses-file"
    XCTAssertThrowsError(try LibraryTransferArchive.decode(archive.encoded()))
    archive.format = LibraryTransferArchive.formatName
    var library = MusicLibrary(); library.add(song("one"))
    archive.library = library
    var json = try XCTUnwrap(JSONSerialization.jsonObject(with: archive.encoded()) as? [String: Any])
    var body = try XCTUnwrap(json["library"] as? [String: Any])
    let songs = try XCTUnwrap(body["songs"] as? [Any]); body["songs"] = songs + songs
    json["library"] = body
    XCTAssertThrowsError(try LibraryTransferArchive.decode(JSONSerialization.data(withJSONObject: json)))
  }

  func testAppleMusicMatchingRejectsCoversRemixesWrongDurationsAndCensoredVersions() {
    let track = LibraryCatalogueTrack(id: "apple:one", title: "Blinding Lights", artist: "The Weeknd",
      album: "After Hours", durationSeconds: 200, isExplicit: true)
    let exact = Song(videoId: "exact", title: track.title, artist: track.artist,
      durationText: "3:20", albumName: track.album, isExplicit: true)
    var cover = exact; cover.artist = "Revelries"
    var remix = exact; remix.title += " (Remix)"
    var clean = exact; clean.isExplicit = false
    var wrongTime = exact; wrongTime.durationText = "4:00"
    var clip = exact; clip.videoThumbnail = true
    var unmarkedClean = exact; unmarkedClean.isExplicit = nil; unmarkedClean.title += " (Clean)"
    XCTAssertNil(LibraryImportPlan.match(track, candidates: [cover, remix, clean, wrongTime, clip]))
    XCTAssertNil(LibraryImportPlan.match(track, candidates: [unmarkedClean]))
    XCTAssertEqual(LibraryImportPlan.match(track, candidates: [cover, exact])?.id, "exact")
    var unknown = track; unknown.album = nil; unknown.durationSeconds = nil
    var alternate = exact; alternate.albumName = "Compilation"
    XCTAssertNil(LibraryImportPlan.match(unknown, candidates: [exact, alternate]))
  }

  func testAppleMusicImportReportsUnmatchedAndNetworkFailuresAndAddsOnlyResolvedSongs() async throws {
    let url = state(); defer { try? FileManager.default.removeItem(at: url) }
    let tracks = [
      LibraryCatalogueTrack(id: "apple:1", title: "One", artist: "Artist", favorite: true),
      LibraryCatalogueTrack(id: "apple:2", title: "Two", artist: "Artist"),
      LibraryCatalogueTrack(id: "apple:3", title: "Three", artist: "Artist")]
    let archive = LibraryTransferArchive(source: "appleMusic", catalogueTracks: tracks)
    let plan = try await LibraryImportPlan.prepare(archive.encoded(), search: { query in
      if query == "One Artist" { return [Song(videoId: "youtube-one", title: "One", artist: "Artist")] }
      if query == "Three Artist" { throw URLError(.notConnectedToInternet) }
      return []
    })
    XCTAssertEqual(plan.unmatched.map(\.id), ["apple:2", "apple:3"])
    XCTAssertFalse(plan.unmatched[0].requestFailed); XCTAssertTrue(plan.unmatched[1].requestFailed)
    let app = model(url)
    try app.importLibrary(plan); try app.importLibrary(plan)
    XCTAssertEqual(model(url).musicLibrary.songs.map(\.id), ["youtube-one"])
    XCTAssertTrue(model(url).musicLibrary.isFavorite("youtube-one"))
    XCTAssertFalse(app.musicLibrary.songs.contains { $0.id.hasPrefix("apple:") })
  }

  func testCancelledPreparationAndFailedSaveNeverPartiallyModifyTheLibrary() async throws {
    let url = state(); defer { try? FileManager.default.removeItem(at: url) }
    let app = model(url); app.addToMusicLibrary(song("existing"))
    let archive = LibraryTransferArchive(source: "appleMusic", catalogueTracks: [
      LibraryCatalogueTrack(id: "apple:1", title: "One", artist: "Artist")])
    do {
      _ = try await LibraryImportPlan.prepare(archive.encoded(), search: { _ in throw CancellationError() })
      XCTFail("Expected cancellation")
    } catch is CancellationError {} catch { XCTFail("Unexpected error: \(error)") }
    XCTAssertEqual(app.musicLibrary.songs.map(\.id), ["existing"])
    let blocked = url.appendingPathComponent("state.json")
    let target = model(blocked)
    target.musicLibrary.add(song("kept-in-memory"))
    let plan = try await LibraryImportPlan.prepare(app.exportLibrary().encoded())
    XCTAssertThrowsError(try target.importLibrary(plan), "Parent path is a regular file")
    XCTAssertEqual(target.musicLibrary.songs.map(\.id), ["kept-in-memory"])
    XCTAssertEqual(model(url).musicLibrary.songs.map(\.id), ["existing"])
  }
}

private actor CatalogueImportAuditSearch {
  let url: URL
  var candidates: [String: [Song]]
  init(url: URL) {
    self.url = url
    candidates = (try? JSONDecoder().decode([String: [Song]].self, from: Data(contentsOf: url))) ?? [:]
  }
  func search(_ query: String) async throws -> [Song] {
    if let cached = candidates[query] { return cached }
    let result = try await MusicRepository.shared.search(query, filter: .songs).compactMap(\.track)
    candidates[query] = result
    try JSONEncoder().encode(candidates).write(to: url, options: .atomic)
    return result
  }
  func searchVideos(_ query: String) async throws -> [Song] {
    let key = "videos:" + query
    if let cached = candidates[key] { return cached }
    let result = try await MusicRepository.shared.search(query, filter: .videos).compactMap(\.track)
    candidates[key] = result
    try JSONEncoder().encode(candidates).write(to: url, options: .atomic)
    return result
  }
}

private actor LibraryDownloadProbe {
  private var started: [String] = []
  private var active = 0
  private var peak = 0
  let delay: Duration
  var failOnce: Set<String>
  init(delay: Duration = .milliseconds(60), failOnce: Set<String> = []) { self.delay = delay; self.failOnce = failOnce }
  func download(_ id: String) async throws -> URL {
    started.append(id); active += 1; peak = max(peak, active)
    defer { active -= 1 }
    try await Task.sleep(for: delay)
    try Task.checkCancellation()
    if failOnce.remove(id) != nil { throw URLError(.cannotConnectToHost) }
    let output = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".m4a")
    try Data([1, 2, 3, 4]).write(to: output)
    return output
  }
  func snapshot() -> (started: [String], peak: Int) { (started, peak) }
}

private extension Duration {
  var auditMilliseconds: Double { Double(components.seconds) * 1000 + Double(components.attoseconds) / 1e15 }
}
