import XCTest
@testable import BitchPlay

@MainActor final class MusicLibraryTests: XCTestCase {
  func testMetadataUpgradeRenamesExistingDownloadsAndPersistsPlaybackPath() async throws {
    let state = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let folder = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
      .appendingPathComponent("Downloads", isDirectory: true)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let source = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "tagged", withExtension: "m4a",
      subdirectory: "Fixtures/LocalAudio"))
    let name = UUID().uuidString + ".m4a"
    let original = folder.appendingPathComponent(name)
    try FileManager.default.copyItem(at: source, to: original)
    let app = AppModel(stateURL: state, scrobblePreferences: nil, cacheArtwork: { _ in nil },
      prepareDownloadAudio: { try await DownloadAudioMetadata.prepare($0, song: $1) },
      sessionIsSignedIn: { false })
    defer {
      try? FileManager.default.removeItem(at: original)
      for record in app.downloads { try? FileManager.default.removeItem(at: record.fileURL) }
      try? FileManager.default.removeItem(at: state)
    }
    let song = Song(videoId: "metadata-migration-\(UUID().uuidString)", title: "Migration test", artist: "Artist")
    app.downloads = [DownloadRecord(song: song, fileName: name, downloadedAt: .now)]
    app.addToMusicLibrary(song)
    await app.upgradeDownloadedAudioMetadata()
    let upgraded = try XCTUnwrap(app.downloads.first)
    XCTAssertNotEqual(upgraded.fileName, name)
    XCTAssertTrue(upgraded.fileName.hasPrefix("Artist - Migration test"))
    XCTAssertEqual(upgraded.audioMetadataVersion, DownloadAudioMetadata.version)
    XCTAssertTrue(FileManager.default.fileExists(atPath: upgraded.fileURL.path))
    XCTAssertFalse(FileManager.default.fileExists(atPath: original.path))
    let restored = model(state)
    XCTAssertEqual(restored.downloads.first?.fileName, upgraded.fileName)
    XCTAssertEqual(restored.musicLibrary, app.musicLibrary)
    await app.upgradeDownloadedAudioMetadata()
    XCTAssertEqual(app.downloads.first?.fileName, upgraded.fileName)
  }

  func testRemovingDownloadedFilesKeepsLibraryPlaylistAndOtherDownloadsAcrossRelaunch() async throws {
    let state = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let app = model(state)
    let tracks = [song("remove-a"), song("remove-b"), song("keep-c")]
    for track in tracks { app.addToMusicLibrary(track) }
    app.createPlaylist(named: "Keep playlist", songs: tracks)
    let library = app.musicLibrary
    let playlists = app.playlists
    let folder = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
      .appendingPathComponent("Downloads", isDirectory: true)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    app.downloads = try tracks.map { track in
      let name = UUID().uuidString + ".m4a"
      try Data([1, 2, 3]).write(to: folder.appendingPathComponent(name))
      return DownloadRecord(song: track, fileName: name, downloadedAt: .now)
    }
    let records = app.downloads
    defer {
      for record in records { try? FileManager.default.removeItem(at: record.fileURL) }
      try? FileManager.default.removeItem(at: state)
    }
    XCTAssertEqual(app.downloadedSongIDs, Set(tracks.map(\.id)))
    app.downloadStates = Dictionary(uniqueKeysWithValues: tracks.map { ($0.id, .complete) })
    try await app.removeDownloads([tracks[0].id, tracks[1].id, "not-downloaded"])
    XCTAssertEqual(app.downloadedSongIDs, [tracks[2].id])
    XCTAssertEqual(app.downloads, [records[2]])
    XCTAssertEqual(app.musicLibrary, library)
    XCTAssertEqual(app.playlists, playlists)
    XCTAssertNil(app.downloadStates[tracks[0].id])
    XCTAssertEqual(app.downloadStates[tracks[2].id], .complete)
    XCTAssertFalse(FileManager.default.fileExists(atPath: records[0].fileURL.path))
    XCTAssertFalse(FileManager.default.fileExists(atPath: records[1].fileURL.path))
    XCTAssertTrue(FileManager.default.fileExists(atPath: records[2].fileURL.path))
    let restored = model(state)
    XCTAssertEqual(restored.downloads, [records[2]])
    XCTAssertEqual(restored.musicLibrary, library)
    XCTAssertEqual(restored.playlists, playlists)
    app.downloads.append(records[0])
    XCTAssertEqual(app.downloadedSongIDs, [tracks[2].id, tracks[0].id], "Membership must refresh after an insertion")
    try await app.removeDownloads([tracks[0].id])
    XCTAssertEqual(app.downloadedSongIDs, [tracks[2].id], "Missing files must not leave stale download badges")
  }

  func testSavedDownloadCollectionWithoutCatalogueCompletenessStillDecodes() throws {
    let record = SavedDownloadCollection(id: "VLlegacy", title: "Legacy", subtitle: "", isPlaylist: true, videoIDs: ["one"])
    var json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(record)) as? [String: Any])
    json.removeValue(forKey: "catalogueComplete")
    let decoded = try JSONDecoder().decode(SavedDownloadCollection.self, from: JSONSerialization.data(withJSONObject: json))
    XCTAssertEqual(decoded.videoIDs, ["one"])
    XCTAssertNil(decoded.catalogueComplete)
  }

  func testCollectionDownloadProgressKeepsItsOwnTracksAndHandlesPartialFailures() {
    let progress = CollectionDownloadProgress(songIDs: ["saved", "queued", "loading", "saved"],
      downloadedIDs: ["saved", "unrelated"], statuses: ["queued": .queued, "loading": .downloading(0.5), "other": .downloading(0.8)])
    XCTAssertEqual(progress.total, 3); XCTAssertEqual(progress.completed, 1)
    XCTAssertEqual(progress.activeIDs, ["queued", "loading"])
    XCTAssertEqual(progress.fraction, 0.5, accuracy: 0.0001)
    XCTAssertTrue(progress.isActive); XCTAssertFalse(progress.isComplete)
    let failed = CollectionDownloadProgress(songIDs: ["saved", "failed", "cancelled"],
      downloadedIDs: ["saved"], statuses: ["failed": .failed("Unavailable"), "cancelled": .cancelled])
    XCTAssertFalse(failed.isActive); XCTAssertFalse(failed.isComplete)
    XCTAssertEqual(failed.fraction, 1.0 / 3, accuracy: 0.0001)
    XCTAssertTrue(CollectionDownloadProgress(songIDs: ["saved", "saved"], downloadedIDs: ["saved"], statuses: [:]).isComplete)
    XCTAssertFalse(CollectionDownloadProgress(songIDs: [], downloadedIDs: ["saved"], statuses: [:]).isComplete)
    let invalid = CollectionDownloadProgress(songIDs: ["bad", "above", "below", "noFile"], downloadedIDs: [],
      statuses: ["bad": .downloading(.nan), "above": .downloading(4), "below": .downloading(-2), "noFile": .complete])
    XCTAssertEqual(invalid.fraction, 0.25)
    XCTAssertEqual(invalid.completed, 0, "A status without a saved record must not claim a file is available")
  }

  func testRootSectionPreferencesRestoreOrderAndVisibilityWithoutRemovingMusic() throws {
    let state = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: state) }
    let app = model(state)
    let track = song("retained", album: "Retained album")
    app.addToMusicLibrary(track)
    app.createPlaylist(named: "Retained playlist", songs: [track])
    let library = app.musicLibrary
    let playlists = app.playlists
    app.settings.libraryRootLayout = LibraryRootLayout(
      order: ["songs", "downloads", "albums", "artists", "playlists"], hidden: ["songs", "downloads"])
    app.save()
    let restored = model(state)
    let layout = try XCTUnwrap(restored.settings.libraryRootLayout)
    XCTAssertEqual(layout.orderedSections, [.songs, .downloads, .albums, .artists, .playlists])
    XCTAssertEqual(layout.visibleSections, [.albums, .artists, .playlists])
    XCTAssertEqual(restored.musicLibrary, library)
    XCTAssertEqual(restored.playlists, playlists)
    var legacy = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(app.settings)) as? [String: Any])
    legacy.removeValue(forKey: "libraryRootLayout")
    let old = try JSONDecoder().decode(Settings.self, from: JSONSerialization.data(withJSONObject: legacy))
    XCTAssertNil(old.libraryRootLayout)
    XCTAssertEqual((old.libraryRootLayout ?? LibraryRootLayout()).visibleSections, LibraryRootSection.allCases)
  }

  func testRootSectionLayoutToleratesUnknownAndRepeatedSectionsAndCanHideEverything() throws {
    var layout = LibraryRootLayout(order: ["unknown", "songs", "songs", "albums"], hidden: ["unknown", "albums"])
    XCTAssertEqual(layout.orderedSections, [.songs, .albums, .playlists, .artists, .downloads])
    XCTAssertEqual(layout.visibleSections, [.songs, .playlists, .artists, .downloads])
    layout.hidden = Set(LibraryRootSection.allCases.map(\.rawValue))
    let decoded = try JSONDecoder().decode(LibraryRootLayout.self, from: JSONEncoder().encode(layout))
    XCTAssertTrue(decoded.visibleSections.isEmpty)
    XCTAssertEqual(decoded.orderedSections, layout.orderedSections)
  }

  func testSnapshotMetadataRefreshKeepsLocalImportsAndInvalidatesChangedArtistProjections() throws {
    let state = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: state) }
    let app = model(state)
    let saved = song("saved-metadata", album: "Saved album")
    var local = song("local-metadata", album: "Local album")
    local.localFile = "local-metadata.caf"
    app.localSongs = [local]
    app.addToMusicLibrary(saved)
    let snapshot = app.browsingLibrarySnapshot
    app.musicLibrary.setFavorite(true, song: saved)
    let refreshed = app.browsingLibrarySnapshot
    XCTAssertEqual(refreshed.albums, snapshot.albums)
    XCTAssertEqual(refreshed.songsByID, snapshot.songsByID)
    XCTAssertTrue(refreshed.library.isFavorite(saved.id))
    XCTAssertNotNil(refreshed.songsByID[local.id])
    XCTAssertFalse(app.musicLibrary.songs.contains { $0.id == local.id }, "Derived imports must not be copied into persisted library metadata")
    let profile = BrowseItem(browseId: "UC-new-favorite", title: "New favourite", subtitle: "Artist", kind: .artist)
    app.musicLibrary.setArtistFavorite(true, id: "browse:UC-new-favorite", profile: profile)
    XCTAssertTrue(app.browsingLibrarySnapshot.artists.contains { $0.id == "browse:UC-new-favorite" })
    var enriched = saved
    enriched.title = "Updated title"
    app.musicLibrary.add(enriched)
    XCTAssertEqual(app.browsingLibrarySnapshot.songsByID[saved.id]?.title, "Updated title")
    app.localSongs = []
    XCTAssertNil(app.browsingLibrarySnapshot.songsByID[local.id])
    XCTAssertNotNil(app.browsingLibrarySnapshot.songsByID[saved.id])
  }
  func testLargeLibraryPinLookupCostWithNoPinsAndAlbumPinsOnly() throws {
    let state = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: state) }
    let app = model(state)
    let records = (0..<5000).map { index in
      LibrarySongRecord(song: song("large-pin-\(index)", album: "Album \(index / 10)"),
        addedAt: Date(timeIntervalSince1970: Double(index)), individuallyAdded: true, collectionIDs: [])
    }
    app.musicLibrary = MusicLibrary(songs: records)
    let albumID = try XCTUnwrap(app.browsingLibrarySnapshot.albums.first?.id)
    let clock = ContinuousClock()
    var started = clock.now
    for _ in 0..<50 { XCTAssertTrue(app.pinnedLibraryItems.isEmpty) }
    print("LIBRARY_PIN_LOOKUP tracks=5000 iterations=50 pins=0 elapsed=\(started.duration(to: clock.now))")
    XCTAssertTrue(app.toggleLibraryAlbumPin(albumID))
    started = clock.now
    for _ in 0..<50 { XCTAssertEqual(app.pinnedLibraryItems.map(\.id), [albumID]) }
    print("LIBRARY_PIN_LOOKUP tracks=5000 iterations=50 pins=1-album elapsed=\(started.duration(to: clock.now))")
    XCTAssertEqual(app.musicLibrary.songs.count, 5000)
  }
  func testAlbumAndPlaylistPinsKeepTheirCombinedInsertionOrderAcrossRelaunch() throws {
    let state = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: state) }
    let app = model(state)
    app.addToMusicLibrary(song("one", album: "First album"))
    app.addToMusicLibrary(song("two", album: "Second album"))
    app.createPlaylist(named: "Playlist", songs: [song("three")])
    let playlist = try XCTUnwrap(app.playlists.first)
    let playlistID = LibraryPlaylistEntry.localID(playlist.id)
    let firstID = try XCTUnwrap(app.musicLibrary.albums.first { $0.title == "First album" }?.id)
    let secondID = try XCTUnwrap(app.musicLibrary.albums.first { $0.title == "Second album" }?.id)
    XCTAssertTrue(app.togglePinnedPlaylist(playlistID))
    XCTAssertTrue(app.toggleLibraryAlbumPin(firstID))
    XCTAssertTrue(app.toggleLibraryAlbumPin(secondID))
    let order = ["playlist:" + playlistID, firstID, secondID]
    XCTAssertEqual(app.pinnedLibraryItems.map(\.id), order)
    app.setPinnedPlaylistAction(.shuffle, id: playlistID)
    XCTAssertEqual(app.pinnedLibraryItems.map(\.id), order)
    let restored = model(state)
    XCTAssertEqual(restored.pinnedLibraryItems.map(\.id), order)
    XCTAssertEqual(restored.pinnedLibraryItems.first?.action, .shuffle)
    XCTAssertFalse(restored.toggleLibraryAlbumPin(firstID))
    XCTAssertTrue(restored.toggleLibraryAlbumPin(firstID))
    XCTAssertEqual(restored.pinnedLibraryItems.map(\.id), ["playlist:" + playlistID, secondID, firstID])
    restored.deletePlaylist(playlist.id)
    XCTAssertEqual(restored.settings.libraryPinOrder, [secondID, firstID])
    XCTAssertEqual(restored.musicLibrary.songs.count, 2)
  }

  func testLegacyPlaylistPinsJoinAlbumsAndKeepCurrentMetadataAndTapActions() throws {
    let state = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: state) }
    let app = model(state)
    app.addToMusicLibrary(song("album-track", album: "Pinned album"))
    let albumID = try XCTUnwrap(app.musicLibrary.albums.first?.id)
    XCTAssertTrue(app.toggleLibraryAlbumPin(albumID))
    app.createPlaylist(named: "Pinned playlist", songs: [song("playlist-track")])
    let local = try XCTUnwrap(app.playlists.first)
    let localID = LibraryPlaylistEntry.localID(local.id)
    app.accountPlaylists = [AccountPlaylist(id: "remote", title: "Account playlist", subtitle: "Owner", thumbnailURL: nil)]
    let oldIDs = [localID, "VLremote", localID, "not-loaded"]
    app.settings.pinnedPlaylists = oldIDs
    XCTAssertEqual(app.pinnedLibraryItems.map(\.id), [albumID, "playlist:" + localID, "playlist:VLremote"])
    XCTAssertEqual(app.settings.pinnedPlaylists, oldIDs, "Reading visible pins must not discard unavailable account entries")
    XCTAssertTrue(app.pinnedLibraryItems.allSatisfy { $0.action == .view })
    XCTAssertEqual(app.pinnedLibraryItems.last?.title(for: .view), "View playlist")
    let settingsData = try JSONEncoder().encode(app.settings)
    XCTAssertNil(try JSONDecoder().decode(Settings.self, from: settingsData).pinnedPlaylistActions)
    app.setPinnedPlaylistAction(.shuffle, id: localID)
    app.setPinnedPlaylistAction(.play, id: "missing")
    XCTAssertNil(app.settings.pinnedPlaylistActions?["missing"])
    app.renamePlaylist(local.id, title: "Renamed playlist")
    let restored = model(state)
    XCTAssertEqual(restored.pinnedLibraryItems.map(\.title), ["Pinned album", "Renamed playlist"])
    XCTAssertEqual(restored.pinnedLibraryItems.last?.action, .shuffle)
    XCTAssertEqual(restored.settings.pinnedPlaylists, oldIDs)
    XCTAssertFalse(restored.togglePinnedPlaylist(localID))
    XCTAssertNil(restored.settings.pinnedPlaylistActions?[localID])
    XCTAssertEqual(restored.libraryNotice?.symbol, "pin.slash")
    XCTAssertEqual(restored.playlists.first?.songs.map(\.id), ["playlist-track"])
    XCTAssertEqual(restored.pinnedLibraryItems.map(\.id), [albumID])
  }

  func testPinnedPlaylistPlaybackUsesCurrentTracksAndDeletionCleansOnlyItsPreference() async throws {
    let state = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: state) }
    let app = model(state)
    app.createPlaylist(named: "Playlist", songs: [song("one"), song("two")])
    let original = try XCTUnwrap(app.playlists.first)
    let id = LibraryPlaylistEntry.localID(original.id)
    XCTAssertTrue(app.togglePinnedPlaylist(id))
    app.setPinnedPlaylistAction(.play, id: id)
    app.updatePlaylist(original.id, title: "Updated", songs: [song("three"), song("two")])
    let currentTracks = try await app.songsForPinnedPlaylist(.local(original))
    XCTAssertEqual(currentTracks.map(\.id), ["three", "two"], "A held menu must not replay the old playlist snapshot")
    let other = page("saved-playlist", songs: [song("saved-one"), song("saved-two")])
    var saved = other; saved.kind = .playlist
    app.musicLibrary.add(saved, songs: saved.songs)
    let collection = try XCTUnwrap(app.musicLibrary.collections.first { $0.kind == .playlist })
    let savedTracks = try await app.songsForPinnedPlaylist(.saved(collection))
    XCTAssertEqual(savedTracks.map(\.id), ["saved-one", "saved-two"])
    app.deletePlaylist(original.id)
    XCTAssertFalse(app.settings.pinnedPlaylists?.contains(id) == true)
    XCTAssertNil(app.settings.pinnedPlaylistActions?[id])
    let deletedTracks = try await app.songsForPinnedPlaylist(.local(original))
    XCTAssertTrue(deletedTracks.isEmpty)
    XCTAssertEqual(app.musicLibrary.tracks(in: collection).map(\.id), ["saved-one", "saved-two"])
  }

  func testAccountPlaylistPinLoadsTheExactPlaylistAndItsContinuation() async throws {
    let first = song("first"), second = song("second")
    let state = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: state) }
    let app = AppModel(stateURL: state, scrobblePreferences: nil,
      detailRequest: { id in
        guard id == "VLexact-playlist" else { throw URLError(.badURL) }
        return DetailPage(browseId: id, title: "Playlist", subtitle: "Owner", kind: .playlist,
          songs: [first], sections: [], continuation: "next-page")
      }, sessionIsSignedIn: { false })
    let playlist = AccountPlaylist(id: "exact-playlist", title: "Playlist", subtitle: "Owner", thumbnailURL: nil)
    app.accountPlaylists = [playlist]
    let tracks = try await app.songsForPinnedPlaylist(.account(playlist), continuation: { token, page in
      guard token == "next-page", page.browseId == "VLexact-playlist" else { throw URLError(.badURL) }
      return ([first, second], nil)
    })
    XCTAssertEqual(tracks.map(\.id), ["first", "second"])
    app.accountPlaylists = []
    let unavailable = try await app.songsForPinnedPlaylist(.account(playlist))
    XCTAssertTrue(unavailable.isEmpty)
  }

  func testAlbumPinsKeepPartialTracksIdentityActionsAndPersistence() throws {
    let state = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: state) }
    let app = model(state)
    var one = song("one", album: "Same title")
    one.albumBrowseId = "first-release"
    var two = song("two", album: "Same title")
    two.albumBrowseId = "other-release"
    app.addToMusicLibrary(one)
    app.addToMusicLibrary(two)
    let initialLibrary = app.musicLibrary.songs
    XCTAssertFalse(app.toggleLibraryAlbumPin("browse:unknown"))
    XCTAssertTrue(app.toggleLibraryAlbumPin("browse:first-release"))
    XCTAssertTrue(app.toggleLibraryAlbumPin("browse:other-release"))
    XCTAssertEqual(app.musicLibrary.songs, initialLibrary)
    XCTAssertFalse(app.musicLibrary.containsCompleteCollection("browse:first-release"))
    XCTAssertEqual(app.libraryNotice?.symbol, "pin.fill")
    app.setLibraryAlbumPinAction(.shuffle, id: "browse:first-release")
    let restored = model(state)
    XCTAssertEqual(restored.pinnedLibraryAlbums.map(\.id), ["browse:first-release", "browse:other-release"])
    XCTAssertEqual(restored.pinnedLibraryAlbums.first?.pin.action, .shuffle)
    XCTAssertEqual(restored.musicLibrary.tracks(in: try XCTUnwrap(restored.pinnedLibraryAlbums.first?.collection)).map(\.id), ["one"])
    one.thumbnailURL = URL(string: "https://example.com/refreshed.jpg")
    one.albumName = "Refreshed title"
    restored.addToMusicLibrary(one)
    XCTAssertEqual(restored.pinnedLibraryAlbums.first?.collection.artworkURL, one.thumbnailURL)
    XCTAssertEqual(restored.pinnedLibraryAlbums.first?.collection.title, "Refreshed title")
    XCTAssertEqual(restored.pinnedLibraryAlbums.first?.pin.action, .shuffle)
    restored.removeFromMusicLibrary(two)
    XCTAssertEqual(restored.pinnedLibraryAlbums.map(\.id), ["browse:first-release"])
    XCTAssertEqual(restored.musicLibrary.albumPins?.map(\.id), ["browse:first-release"])
    XCTAssertFalse(restored.toggleLibraryAlbumPin("browse:first-release"))
    XCTAssertEqual(restored.libraryNotice?.symbol, "pin.slash")
    XCTAssertTrue(restored.musicLibrary.contains("one"))
    XCTAssertTrue(model(state).pinnedLibraryAlbums.isEmpty)
  }

  func testAlbumPinMigrationAndRemovalDoNotUnpinUnrelatedLocalAlbums() throws {
    let state = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: state) }
    let app = model(state)
    let album = page("release", songs: [song("one"), song("two")])
    app.musicLibrary.add(album, songs: album.songs)
    var legacy = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(app.musicLibrary)) as? [String: Any])
    legacy.removeValue(forKey: "albumPins")
    app.musicLibrary = try JSONDecoder().decode(MusicLibrary.self, from: JSONSerialization.data(withJSONObject: legacy))
    XCTAssertNil(app.musicLibrary.albumPins)
    var local = song("local", album: "Local release")
    local.localFile = "fixture.m4a"
    app.localSongs = [local]
    let localID = MusicLibrary.albumID(local)
    XCTAssertTrue(app.toggleLibraryAlbumPin(localID))
    XCTAssertTrue(app.toggleLibraryAlbumPin("browse:release"))
    let one = try XCTUnwrap(app.musicLibrary.songs.first { $0.id == "one" }?.song)
    app.removeFromMusicLibrary(one)
    XCTAssertEqual(app.pinnedLibraryAlbums.map(\.id), [localID, "browse:release"])
    let remaining = try XCTUnwrap(app.browsingMusicLibrary.albums.first { $0.id == "browse:release" })
    XCTAssertEqual(remaining.songIDs, ["two"])
    app.removeFromMusicLibrary(remaining)
    XCTAssertEqual(app.pinnedLibraryAlbums.map(\.id), [localID])
    XCTAssertEqual(app.musicLibrary.albumPins?.map(\.id), [localID])
    app.musicLibrary.setAlbumPinAction(.play, id: "missing")
    XCTAssertEqual(app.musicLibrary.albumPins?.first?.action, .view)
  }

  func testDownloadedProjectionKeepsReleaseIdentityPlaylistOrderAndPartialOfflineTracks() throws {
    var first = song("one", album: "Same title")
    first.albumBrowseId = "release-a"
    var second = song("two", album: "Same title")
    second.albumBrowseId = "release-b"
    let third = song("three", album: "Another album")
    let records = [first, second, third].enumerated().map {
      DownloadRecord(song: $0.element, fileName: "\($0.offset).m4a", downloadedAt: Date(timeIntervalSince1970: Double($0.offset)))
    }
    let saved = [
      SavedDownloadCollection(id: "release-a", title: "Same title", subtitle: "Artist", isPlaylist: false, videoIDs: ["one", "missing", "one"]),
      SavedDownloadCollection(id: "VLmix", title: "Mix", subtitle: "Playlist", isPlaylist: true, videoIDs: ["three", "missing", "two", "three"])
    ]
    let projection = DownloadedMusicSnapshot(records: records, saved: saved)
    XCTAssertEqual(projection.albums.filter { $0.title == "Same title" }.count, 2)
    XCTAssertEqual(Set(projection.albums.map(\.id)).intersection(["release-a", "release-b"]).count, 2)
    XCTAssertEqual(projection.playlists.first?.songs.map(\.id), ["three", "two"])
    XCTAssertTrue(projection.playlists.first?.songs.allSatisfy { $0.localFile?.hasPrefix("Downloads/") == true } == true)
    XCTAssertTrue(records.allSatisfy { !$0.song.isLocal })
    let removed = DownloadedMusicSnapshot(records: Array(records.prefix(1)), saved: saved)
    XCTAssertTrue(removed.playlists.isEmpty)
    XCTAssertEqual(removed.albums.count, 1)
    XCTAssertEqual(removed.albums.first?.songs.map(\.id), ["one"])
  }
  func testDownloadedSnapshotRefreshesMetadataAndCollectionsWithoutAddingToLibrary() throws {
    let state = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: state) }
    let app = model(state)
    var track = song("download-only", album: "Offline album")
    app.downloads = [.init(song: track, fileName: "offline.m4a", downloadedAt: .now)]
    XCTAssertEqual(app.downloadedMusicSnapshot.originalsByID[track.id], track)
    XCTAssertTrue(app.downloadedMusicSnapshot.songs.first?.isLocal == true)
    XCTAssertTrue(app.musicLibrary.songs.isEmpty)
    track.title = "Updated title"
    app.downloads[0].song = track
    XCTAssertEqual(app.downloadedMusicSnapshot.originalsByID[track.id]?.title, "Updated title")
    app.downloadCollections = [.init(id: "VL-offline", title: "Updated playlist", subtitle: "", isPlaylist: true,
      videoIDs: [track.id, "missing", track.id])]
    XCTAssertEqual(app.downloadedMusicSnapshot.playlists.first?.title, "Updated playlist")
    XCTAssertEqual(app.downloadedMusicSnapshot.playlists.first?.songs.map(\.id), [track.id])
    app.downloads = []
    XCTAssertTrue(app.downloadedMusicSnapshot.playlists.isEmpty)
    XCTAssertTrue(app.downloadedMusicSnapshot.librarySnapshot.artists.isEmpty)
    XCTAssertTrue(app.musicLibrary.songs.isEmpty)
  }
  func testPlaylistGridPreferenceReadsOldSettingsAndPersistsWithoutChangingSort() throws {
    let old = Data(#"{"filter":"All Playlists","sort":"Title","descending":true}"#.utf8)
    var preferences = try JSONDecoder().decode(LibraryPlaylistPreferences.self, from: old)
    XCTAssertNil(preferences.grid)
    preferences.grid = true
    let restored = try JSONDecoder().decode(LibraryPlaylistPreferences.self, from: JSONEncoder().encode(preferences))
    XCTAssertEqual(restored.grid, true)
    XCTAssertEqual(restored.sort, .title)
    XCTAssertTrue(restored.descending)
    XCTAssertEqual(restored.filter, .all)
  }
  private func song(_ id: String, album: String? = nil) -> Song {
    Song(videoId: id, title: "Track " + id, artist: "Artist", albumName: album)
  }
  private func page(_ id: String = "album", songs: [Song] = [], continuation: String? = nil) -> DetailPage {
    DetailPage(browseId: id, title: "Release", subtitle: "Artist",
      thumbnailURL: URL(string: "https://example.com/cover.jpg"), kind: .album,
      songs: songs, sections: [], description: nil, continuation: continuation)
  }
  private func model(_ state: URL) -> AppModel {
    AppModel(stateURL: state, scrobblePreferences: nil, sessionIsSignedIn: { false })
  }
  func testAddingSameRecordingEnrichesItWithoutDuplicatingOrChangingAddedDate() {
    var library = MusicLibrary()
    var full = song("exact", album: "Album")
    full.thumbnailURL = URL(string: "https://example.com/art.jpg")
    full.isExplicit = true
    library.add(full, at: Date(timeIntervalSince1970: 10))
    library.add(song("exact"), at: Date(timeIntervalSince1970: 20))
    library.add(song("other", album: "Album"))
    XCTAssertEqual(library.songs.count, 2)
    XCTAssertEqual(library.songs.first?.song.thumbnailURL, full.thumbnailURL)
    XCTAssertEqual(library.songs.first?.song.isExplicit, true)
    XCTAssertEqual(library.songs.first?.addedAt, Date(timeIntervalSince1970: 10))
    XCTAssertEqual(library.albums.count, 1)
  }
  func testSameTitleFromDifferentArtistsAndDifferentReleaseIDsStayDistinct() {
    var library = MusicLibrary()
    var first = song("one", album: "Same title")
    var second = song("two", album: "Same title")
    second.artist = "Another artist"
    library.add(first)
    library.add(second)
    XCTAssertEqual(library.albums.count, 2)
    first.albumBrowseId = "release-one"
    second.artist = first.artist
    second.albumBrowseId = "release-two"
    library.add(first)
    library.add(second)
    XCTAssertEqual(Set(library.albums.map(\.id)), ["browse:release-one", "browse:release-two"])
  }
  func testIndividualSelectionsStayPartialUntilCompleteAlbumAdditionAndPersist() async throws {
    let state = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: state) }
    let app = model(state)
    var selected = song("selected", album: "Release")
    selected.albumBrowseId = "release-id"
    selected.thumbnailURL = URL(string: "https://example.com/cover.jpg")
    app.addToMusicLibrary(selected)
    var another = song("another", album: "Release")
    another.albumBrowseId = "release-id"
    app.addToMusicLibrary(another)
    let partial = try XCTUnwrap(model(state).musicLibrary.albums.first)
    XCTAssertEqual(partial.browseID, "release-id")
    XCTAssertEqual(Set(partial.songIDs), ["selected", "another"])
    XCTAssertFalse(app.musicLibrary.containsCollection(partial.id))
    XCTAssertEqual(app.musicLibrary.tracks(in: partial).count, 2)
    let firstPage = page("release-id", songs: [song("first"), selected], continuation: "remaining")
    let remaining = [another, song("last")]
    try await app.addToMusicLibrary(firstPage) { token, loaded in
      XCTAssertEqual(token, "remaining")
      XCTAssertEqual(loaded.browseId, "release-id")
      return (remaining, nil)
    }
    let restored = model(state).musicLibrary
    let complete = try XCTUnwrap(restored.albums.first)
    XCTAssertEqual(restored.albums.count, 1)
    XCTAssertTrue(restored.containsCollection(partial.id))
    XCTAssertEqual(restored.tracks(in: complete).map(\.id), ["first", "selected", "another", "last"])
    XCTAssertTrue(restored.songs.filter { ["selected", "another"].contains($0.id) }.allSatisfy(\.individuallyAdded))
    XCTAssertTrue(restored.songs.allSatisfy { $0.song.albumBrowseId == "release-id" })
  }

  func testCompleteAlbumStateReturnsToPartialAfterRemovalAndRestoresAfterReaddingSong() throws {
    var library = MusicLibrary()
    let album = page("release", songs: [song("one"), song("two"), song("three")])
    library.add(album, songs: album.songs)
    XCTAssertTrue(library.containsCompleteCollection("browse:release"))
    let second = try XCTUnwrap(library.songs.first { $0.id == "two" }?.song)
    library.removeSong(second.id)
    XCTAssertFalse(library.containsCompleteCollection("browse:release"))
    XCTAssertFalse(library.containsCompleteCollection("browse:release", catalogue: album))
    XCTAssertEqual(library.albums.first?.songIDs, ["one", "three"])
    library = try JSONDecoder().decode(MusicLibrary.self, from: JSONEncoder().encode(library))
    XCTAssertFalse(library.containsCompleteCollection("browse:release"))
    library.add(second)
    XCTAssertTrue(library.containsCompleteCollection("browse:release"))
    XCTAssertEqual(library.albums.first?.songIDs, ["one", "two", "three"])
  }
  func testAllIndividuallyAddedTracksCountAsCompleteOnlyWithWholeMatchingCatalogue() {
    var library = MusicLibrary()
    var one = song("one", album: "Release")
    one.albumBrowseId = "release"
    var two = song("two", album: "Release")
    two.albumBrowseId = "release"
    let album = page("release", songs: [one, two])
    library.add(one)
    XCTAssertFalse(library.containsCompleteCollection("browse:release", catalogue: album))
    library.add(two)
    XCTAssertTrue(library.containsCompleteCollection("browse:release", catalogue: album))
    XCTAssertFalse(library.containsCompleteCollection("browse:release", catalogue: page("other", songs: [one, two])))
    XCTAssertFalse(library.containsCompleteCollection("browse:release", catalogue: page("release", songs: [one], continuation: "more")))
    library.removeSong("one")
    XCTAssertFalse(library.containsCompleteCollection("browse:release", catalogue: album))
  }
  func testLegacyCompleteAlbumDetectsRemovalAndRemovingAlbumRemovesIndividualSelectionsToo() throws {
    let state = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: state) }
    let app = model(state)
    let album = page("release", songs: [song("one"), song("two")])
    app.musicLibrary.add(album, songs: album.songs)
    var legacy = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(app.musicLibrary)) as? [String: Any])
    var rows = try XCTUnwrap(legacy["collections"] as? [[String: Any]])
    rows[0].removeValue(forKey: "catalogueSongIDs")
    legacy["collections"] = rows
    app.musicLibrary = try JSONDecoder().decode(MusicLibrary.self, from: JSONSerialization.data(withJSONObject: legacy))
    XCTAssertTrue(app.musicLibrary.containsCompleteCollection("browse:release"))
    let one = try XCTUnwrap(app.musicLibrary.songs.first { $0.id == "one" }?.song)
    app.removeFromMusicLibrary(one)
    XCTAssertFalse(app.musicLibrary.containsCompleteCollection("browse:release"))
    app.addToMusicLibrary(one)
    app.addToMusicLibrary(song("unrelated", album: "Other album"))
    let restoredAlbum = try XCTUnwrap(app.musicLibrary.albums.first { $0.id == "browse:release" })
    app.removeFromMusicLibrary(restoredAlbum)
    let restored = model(state).musicLibrary
    XCTAssertFalse(restored.containsCompleteCollection("browse:release"))
    XCTAssertEqual(restored.songs.map(\.id), ["unrelated"])
  }

  func testAlbumAdditionPreservesOrderAndInheritsCoverAndReleaseIdentity() {
    var library = MusicLibrary()
    let album = page(songs: [song("two"), song("one")])
    library.add(album, songs: album.songs + [song("two")])
    XCTAssertEqual(library.collections.first?.songIDs, ["two", "one"])
    XCTAssertEqual(library.albums.count, 1)
    XCTAssertEqual(library.tracks(in: library.albums[0]).map(\.id), ["two", "one"])
    XCTAssertTrue(library.songs.allSatisfy { $0.song.albumBrowseId == "album" })
    XCTAssertTrue(library.songs.allSatisfy { $0.song.thumbnailURL == album.thumbnailURL })
  }
  func testImportedPartialAlbumKeepsTheLabelsSequenceAndTrackNumbersAfterRelaunch() throws {
    let albumID = "MPREtrinity-fixture"
    let first = Song(videoId: "z-first", title: "Initialisation", artist: "Laylow", durationText: "0:32",
      albumName: "TRINITY", albumBrowseId: albumID)
    let omitted = Song(videoId: "y-second", title: "MEGATRON", artist: "Laylow", durationText: "2:56",
      albumName: "TRINITY", albumBrowseId: albumID)
    let third = Song(videoId: "x-third", title: "DEHORS DANS LA NIGHT", artist: "Laylow", durationText: "3:08",
      albumName: "TRINITY", albumBrowseId: albumID)
    let imported = Song(videoId: "a-variant", title: third.title, artist: third.artist, durationText: "3:09",
      albumName: third.albumName, albumBrowseId: albumID)
    var library = MusicLibrary()
    library.add(imported)
    library.add(first)
    let collection = try XCTUnwrap(library.albums.first)
    let order = LibraryAlbumTrackOrder.catalogueIDs([first, omitted, third], saved: [imported, first])
    library.rememberAlbumOrder(order, for: collection.id)
    let restored = try JSONDecoder().decode(MusicLibrary.self, from: JSONEncoder().encode(library))
    let album = try XCTUnwrap(restored.albums.first)
    XCTAssertEqual(album.catalogueSongIDs, [first.id, omitted.id, imported.id])
    XCTAssertEqual(restored.tracks(in: album).map(\.id), [first.id, imported.id])
    XCTAssertFalse(restored.contains(omitted.id))
  }
  func testAlbumOrderKeepsLegacySavedVersionsAndRecognizesCompleteImportedAlbum() throws {
    let browseID = "MPREb_n6O0B5kdzXZ"
    let id = MusicLibrary.collectionID(browseID)
    let megatron = Song(videoId: "h1h-4la5Xrk", title: "MEGATRON", artist: "Laylow", durationText: "2:57",
      albumName: "TRINITY", albumBrowseId: browseID, isExplicit: true, musicVideoType: "MUSIC_VIDEO_TYPE_ATV")
    let trinityville = Song(videoId: "JQATkTzD43Y", title: "TRINITYVILLE", artist: "Laylow", durationText: "3:27",
      albumName: "TRINITY", albumBrowseId: browseID, isExplicit: true, musicVideoType: "MUSIC_VIDEO_TYPE_ATV")
    let legacy = Song(videoId: "y6XWegR-HYE", title: megatron.title, artist: megatron.artist,
      durationText: "2:57", albumName: megatron.albumName, albumBrowseId: browseID, isExplicit: true,
      musicVideoType: "MUSIC_VIDEO_TYPE_OMV")
    let release = DetailPage(browseId: browseID, title: "TRINITY", subtitle: "Laylow", kind: .album,
      songs: [megatron, trinityville], sections: [], description: nil)
    var library = MusicLibrary()
    library.add(trinityville)
    library.setFavorite(true, song: legacy)
    XCTAssertTrue(library.containsCompleteCollection(id, catalogue: release))
    library.rememberAlbumOrder(LibraryAlbumTrackOrder.catalogueIDs(release.songs, saved: [trinityville, legacy]), for: id)
    let restored = try JSONDecoder().decode(MusicLibrary.self, from: JSONEncoder().encode(library))
    let collection = try XCTUnwrap(restored.albums.first)
    XCTAssertEqual(restored.tracks(in: collection).map(\.id), [legacy.id, trinityville.id])
    XCTAssertTrue(restored.isFavorite(legacy.id))
    library.removeSong(legacy.id)
    XCTAssertFalse(library.containsCompleteCollection(id, catalogue: release))
  }
  func testRefreshingAndRemovingCollectionRetainsSeparatelyAddedAndSharedSongs() {
    var library = MusicLibrary()
    library.add(song("individual"))
    library.add(page("one"), songs: [song("individual"), song("obsolete"), song("shared")])
    library.add(page("two"), songs: [song("shared")])
    library.add(page("one"), songs: [song("individual"), song("new")])
    XCTAssertFalse(library.contains("obsolete"))
    XCTAssertTrue(library.contains("shared"))
    library.removeCollection("browse:one")
    XCTAssertTrue(library.contains("individual"))
    XCTAssertTrue(library.contains("shared"))
    XCTAssertFalse(library.contains("new"))
    library.removeCollection("browse:two")
    XCTAssertFalse(library.contains("shared"))
  }
  func testRemovingSongUpdatesEverySavedCollectionAndLocalProjectionDoesNotPersistImports() {
    var library = MusicLibrary()
    library.add(page("one"), songs: [song("one"), song("two")])
    library.add(page("two"), songs: [song("one")])
    library.removeSong("one")
    XCTAssertEqual(library.collections.map(\.id), ["browse:one"])
    XCTAssertEqual(library.collections.first?.songIDs, ["two"])
    var local = song("local", album: "Local")
    local.localFile = "local.m4a"
    let display = library.includingLocalMusic([local, local])
    XCTAssertEqual(display.songs.count, 2)
    XCTAssertEqual(library.songs.count, 1)
  }
  func testLibraryPersistsAndOldStateKeepsExistingMusicAndSettings() throws {
    let state = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: state) }
    let app = model(state)
    app.localSongs = [song("import")]
    app.createPlaylist(named: "Keep me", adding: song("playlist-song"))
    app.settings.autoplay = false
    app.addToMusicLibrary(song("saved", album: "Album"))
    let restored = model(state)
    XCTAssertEqual(restored.musicLibrary, app.musicLibrary)
    var old = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: state)) as? [String: Any])
    old.removeValue(forKey: "musicLibrary")
    try JSONSerialization.data(withJSONObject: old).write(to: state)
    let migrated = model(state)
    XCTAssertTrue(migrated.musicLibrary.songs.isEmpty)
    XCTAssertEqual(migrated.localSongs.map(\.id), ["import"])
    XCTAssertEqual(migrated.playlists.first?.name, "Keep me")
    XCTAssertFalse(migrated.settings.autoplay)
    migrated.addToMusicLibrary(song("new"))
    XCTAssertEqual(model(state).localSongs.map(\.id), ["import"])
  }
  func testAddingPaginatedAlbumCommitsCompleteReleaseOnce() async throws {
    let state = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: state) }
    let app = model(state)
    let album = page(songs: [song("one")], continuation: "second")
    let duplicate = song("one"), next = song("two")
    try await app.addToMusicLibrary(album) { token, _ in
      XCTAssertEqual(token, "second")
      return ([duplicate, next], nil)
    }
    XCTAssertEqual(app.musicLibrary.collections.first?.songIDs, ["one", "two"])
    XCTAssertEqual(model(state).musicLibrary.songs.count, 2)
  }
  func testFailedPaginationCannotSavePartialAlbumOrDamageExistingLibrary() async throws {
    let state = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: state) }
    let app = model(state)
    app.addToMusicLibrary(song("existing"))
    let before = app.musicLibrary
    do {
      try await app.addToMusicLibrary(page(songs: [song("partial")], continuation: "broken")) { _, _ in
        throw URLError(.notConnectedToInternet)
      }
      XCTFail("Expected pagination failure")
    } catch { XCTAssertTrue(error is URLError) }
    XCTAssertEqual(app.musicLibrary, before)
    XCTAssertEqual(model(state).musicLibrary, before)
  }
  func testRepeatingContinuationCannotCommitTruncatedRelease() async throws {
    let state = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: state) }
    let app = model(state)
    do {
      try await app.addToMusicLibrary(page(songs: [song("partial")], continuation: "loop")) { _, _ in
        ([], "loop")
      }
      XCTFail("Expected continuation loop failure")
    } catch { XCTAssertTrue(app.musicLibrary.songs.isEmpty) }
    XCTAssertTrue(model(state).musicLibrary.collections.isEmpty)
  }
  func testAddingAlbumToPlaylistPreservesOrderAndExactVersionsWithoutDuplicates() throws {
    let state = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: state) }
    let app = model(state)
    let one = song("original"), anotherVersion = song("other-version"), two = song("second")
    app.createPlaylist(named: "Selection", songs: [one])
    let id = try XCTUnwrap(app.playlists.first?.id)
    app.add([one, two, two, anotherVersion], to: id)
    XCTAssertEqual(model(state).playlists.first?.songs.map(\.id), ["original", "second", "other-version"])
    XCTAssertTrue(app.musicLibrary.songs.isEmpty)
  }

  func testNewLocalPlaylistCanStartEmptyAndSelectedSongsKeepTheirExactIdentity() {
    let state = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: state) }
    let app = model(state)
    app.createPlaylist(named: "   ", songs: [])
    XCTAssertTrue(app.playlists.isEmpty)
    app.createPlaylist(named: " Empty ", songs: [])
    app.createPlaylist(named: "Selected", songs: [song("one"), song("two"), song("one")])
    let restored = model(state)
    XCTAssertEqual(restored.playlists.map(\.name), ["Empty", "Selected"])
    XCTAssertTrue(restored.playlists[0].songs.isEmpty)
    XCTAssertEqual(restored.playlists[1].songs.map(\.id), ["one", "two"])
  }
  func testSongCollationKeepsDisplayedTitleAndMatchesAccentedAndArticleSections() {
    XCTAssertEqual(LibraryCollation.letter("À fleur de toi"), "A")
    XCTAssertEqual(LibraryCollation.letter("The Abyss"), "A")
    XCTAssertEqual(LibraryCollation.letter("The Hills"), "H")
    XCTAssertEqual(LibraryCollation.letter("3AM"), "#")
    XCTAssertEqual(LibraryCollation.letter(" São Paulo "), "S")
    XCTAssertEqual(LibraryCollation.key("The Hills"), "hills")
    XCTAssertEqual(LibraryCollation.letter("ТАЛИЮ"), "#")
  }
  func testSongFiltersAndSortsKeepExactRecordingsAndLocalDownloads() throws {
    var library = MusicLibrary()
    var late = song("late", album: "Album")
    late.title = "The Hills"; late.artist = "Z Artist"
    var early = song("early")
    early.title = "À fleur de toi"; early.artist = "B Artist"
    var local = song("local")
    local.title = "Same"; local.artist = "A Artist"; local.localFile = "local.m4a"
    library.add(late, at: Date(timeIntervalSince1970: 20))
    library.add(early, at: Date(timeIntervalSince1970: 10))
    library.add(local, at: Date(timeIntervalSince1970: 5))
    var preferences = LibrarySongPreferences()
    func ids(_ query: String = "") -> [String] {
      preferences.selectSongs(library.songs, query: query, favorites: ["late"], downloads: ["early"]).map(\.id)
    }
    XCTAssertEqual(ids(), ["early", "late", "local"])
    preferences.select(.title)
    XCTAssertEqual(ids(), ["local", "late", "early"])
    preferences.select(.dateAdded)
    XCTAssertEqual(ids(), ["late", "early", "local"])
    preferences.select(.dateAdded)
    XCTAssertEqual(ids(), ["local", "early", "late"])
    preferences.select(.artist)
    XCTAssertEqual(ids(), ["local", "early", "late"])
    preferences.filter = .favorites
    XCTAssertEqual(ids(), ["late"])
    XCTAssertTrue(ids("Other").isEmpty)
    XCTAssertEqual(ids("Album"), ["late"])
    preferences.filter = .downloaded
    XCTAssertEqual(ids(), ["local", "early"])
    let copy = try JSONDecoder().decode(LibrarySongPreferences.self, from: JSONEncoder().encode(preferences))
    XCTAssertEqual(copy, preferences)
  }
  func testFavoritesAreAvailableWithoutGoogleAndPreferencesRestoreWithoutChangingOtherSettings() throws {
    let state = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: state) }
    let app = model(state)
    let exact = song("favorite")
    app.toggleMusicLibraryFavorite(exact)
    XCTAssertTrue(app.musicLibrary.contains(exact.id))
    XCTAssertTrue(app.isMusicLibraryFavorite(exact))
    var preferences = LibrarySongPreferences()
    preferences.filter = .favorites
    preferences.select(.artist)
    app.settings.librarySongPreferences = preferences
    app.save()
    let restored = model(state)
    XCTAssertTrue(restored.isMusicLibraryFavorite(exact))
    XCTAssertEqual(restored.settings.librarySongPreferences, preferences)
    restored.toggleMusicLibraryFavorite(exact)
    XCTAssertFalse(model(state).isMusicLibraryFavorite(exact))
    XCTAssertTrue(restored.musicLibrary.contains(exact.id))
    restored.removeFromMusicLibrary(exact)
    XCTAssertFalse(restored.isMusicLibraryFavorite(exact))
    var old = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(restored.musicLibrary)) as? [String: Any])
    old.removeValue(forKey: "favoriteOverrides")
    XCTAssertNoThrow(try JSONDecoder().decode(MusicLibrary.self, from: JSONSerialization.data(withJSONObject: old)))
  }
  func testArtistIdentityKeepsNamesakesApartAndGroupsAliasesOfTheSameArtist() {
    var library = MusicLibrary()
    var first = song("first"), alias = song("alias"), namesake = song("namesake")
    first.artist = "Shared Name"; first.artistBrowseId = "UC-one"
    alias.artist = "Shared Name feat. Guest"; alias.artistBrowseId = "UC-one"
    namesake.artist = "Shared Name"; namesake.artistBrowseId = "UC-two"
    library.add(first, at: Date(timeIntervalSince1970: 10))
    library.add(alias, at: Date(timeIntervalSince1970: 20))
    library.add(namesake)
    var local = song("local"), localAlias = song("local-alias")
    local.artist = "Éléa"; localAlias.artist = "elea"
    library.add(local); library.add(localAlias)
    XCTAssertEqual(library.artists.count, 3)
    let artist = library.artists.first { $0.browseID == "UC-one" }
    XCTAssertEqual(artist?.name, "Shared Name")
    XCTAssertEqual(Set(artist?.songs.map(\.id) ?? []), ["first", "alias"])
    XCTAssertEqual(library.artists.first { $0.browseID == nil }?.songs.count, 2)
  }
  func testArtistPortraitRequiresTheExactArtistPageAndNeverUsesAnAlbumCover() async throws {
    let state = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: state) }
    let app = model(state)
    var track = song("song")
    track.artistBrowseId = "UC-exact"
    track.thumbnailURL = URL(string: "https://example.com/album.jpg")
    app.addToMusicLibrary(track)
    let artist = try XCTUnwrap(app.musicLibrary.artists.first)
    let albumCover = track.thumbnailURL
    await app.loadLibraryArtistProfile(artist) { id in
      DetailPage(browseId: id, title: "Album", subtitle: "", thumbnailURL: albumCover,
        kind: .album, songs: [], sections: [])
    }
    XCTAssertNil(app.libraryArtistProfiles["UC-exact"])
    await app.loadLibraryArtistProfile(artist) { _ in
      DetailPage(browseId: "UC-wrong", title: "Other Artist", subtitle: "", kind: .artist, songs: [], sections: [])
    }
    XCTAssertNil(app.libraryArtistProfiles["UC-exact"])
    let portrait = URL(string: "https://example.com/portrait.jpg")
    await app.loadLibraryArtistProfile(artist) { id in
      DetailPage(browseId: id, title: "Exact Artist", subtitle: "", thumbnailURL: portrait,
        kind: .artist, songs: [], sections: [])
    }
    XCTAssertEqual(app.libraryArtistProfiles["UC-exact"]?.thumbnailURL, portrait)
    await app.loadLibraryArtistProfile(artist) { _ in
      XCTFail("A loaded artist profile should be reused")
      throw URLError(.notConnectedToInternet)
    }
    XCTAssertTrue(app.libraryArtistRequests.isEmpty)
  }
  func testArtistFavoritesAndFilterPersistWithoutGoogle() throws {
    let state = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: state) }
    let app = model(state)
    app.addToMusicLibrary(song("saved"))
    let artist = try XCTUnwrap(app.musicLibrary.artists.first)
    app.toggleMusicLibraryArtistFavorite(artist)
    app.settings.libraryArtistFilter = .favorites
    app.settings.libraryArtistAlbums = LibraryArtistAlbumPreferences(grid: false, descending: true)
    app.save()
    let restored = model(state)
    XCTAssertEqual(restored.settings.libraryArtistFilter, .favorites)
    XCTAssertEqual(restored.settings.libraryArtistAlbums, LibraryArtistAlbumPreferences(grid: false, descending: true))
    XCTAssertEqual(restored.musicLibrary.favoriteArtistIDs, [artist.id])
    restored.toggleMusicLibraryArtistFavorite(artist)
    XCTAssertTrue(model(state).musicLibrary.favoriteArtistIDs?.isEmpty == true)
    XCTAssertEqual(restored.musicLibrary.songs.map(\.id), ["saved"])
  }

  func testCatalogueArtistFavoriteSurvivesReloadWithoutImportingDiscography() throws {
    let state = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: state) }
    let app = model(state)
    let artist = DetailPage(browseId: "UC-favorite", title: "The Artist", subtitle: "Artist",
      thumbnailURL: URL(string: "https://example.com/portrait.jpg"), kind: .artist,
      songs: [song("not-added")], sections: [])
    app.toggleCatalogueArtistFavorite(artist)
    let restored = model(state)
    XCTAssertTrue(restored.musicLibrary.songs.isEmpty)
    XCTAssertTrue(restored.musicLibrary.albums.isEmpty)
    let row = try XCTUnwrap(restored.musicLibrary.artists.first)
    XCTAssertEqual(row.id, "browse:UC-favorite")
    XCTAssertEqual(row.name, artist.title)
    XCTAssertTrue(row.songs.isEmpty)
    XCTAssertEqual(restored.musicLibrary.favoriteArtistProfiles?[row.id]?.thumbnailURL, artist.thumbnailURL)
    restored.toggleMusicLibraryArtistFavorite(row)
    XCTAssertTrue(model(state).musicLibrary.artists.isEmpty)
  }

  func testFavoriteArtistKeepsIdentityWhenTracksAreAddedAndRemoved() throws {
    var library = MusicLibrary()
    let first = BrowseItem(browseId: "UC-one", title: "Shared Name", subtitle: "", kind: .artist)
    let namesake = BrowseItem(browseId: "UC-two", title: first.title, subtitle: "", kind: .artist)
    library.setArtistFavorite(true, id: "browse:UC-one", profile: first)
    library.setArtistFavorite(true, id: "browse:UC-two", profile: namesake)
    var track = song("saved"); track.artistBrowseId = first.id; track.artist = first.title
    library.add(track)
    XCTAssertEqual(library.artists.count, 2)
    XCTAssertEqual(library.artists.first { $0.browseID == first.id }?.songs.map(\.id), [track.id])
    library.removeSong(track.id)
    XCTAssertEqual(library.artists.count, 2)
    library.add(track)
    library.setArtistFavorite(false, id: "browse:UC-one")
    XCTAssertEqual(library.artists.count, 2)
    XCTAssertEqual(library.songs.map(\.id), [track.id])
    XCTAssertNil(library.favoriteArtistProfiles?["browse:UC-one"])
  }

  func testLegacyLibraryWithoutFavoriteProfilesAndInvalidProfilesRemainSafe() throws {
    var library = MusicLibrary()
    library.add(song("existing"))
    var legacy = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(library)) as? [String: Any])
    legacy.removeValue(forKey: "favoriteArtistProfiles")
    library = try JSONDecoder().decode(MusicLibrary.self, from: JSONSerialization.data(withJSONObject: legacy))
    library.setArtistFavorite(true, id: "browse:UC-exact", profile:
      BrowseItem(browseId: "UC-wrong", title: "Wrong", subtitle: "", kind: .artist))
    library.refreshFavoriteArtist(BrowseItem(browseId: "UC-exact", title: "Album", subtitle: "", kind: .album))
    XCTAssertNil(library.favoriteArtistProfiles)
    XCTAssertEqual(library.artists.count, 1)
    XCTAssertEqual(library.songs.map(\.id), ["existing"])
  }

  func testAlbumFiltersAndOrderingUseReleaseIdentityAndKeepUnknownYearsLast() throws {
    var library = MusicLibrary()
    var older = page("older", songs: [song("shared"), song("one")])
    older.title = "Z release"; older.subtitle = "Artist • Album • 2020"
    var newer = page("newer", songs: [song("two")])
    newer.title = "A release"; newer.subtitle = "Another Artist • Album • 2025"
    library.add(older, songs: older.songs, at: Date(timeIntervalSince1970: 10))
    library.add(newer, songs: newer.songs, at: Date(timeIntervalSince1970: 20))
    library.add(song("local", album: "Unknown year"))
    XCTAssertEqual(library.albums.first { $0.id == "browse:older" }?.releaseYear, 2020)
    XCTAssertEqual(library.albums.first { $0.id == "browse:older" }?.artistName, "Artist")
    var preferences = LibraryAlbumPreferences()
    preferences.select(.year)
    let years = preferences.selectAlbums(library.albums)
    XCTAssertEqual(years.map(\.releaseYear), [2025, 2020, nil])
    preferences.select(.year)
    XCTAssertEqual(preferences.selectAlbums(library.albums).map(\.releaseYear), [2020, 2025, nil])
    preferences.filter = .downloaded
    XCTAssertEqual(preferences.selectAlbums(library.albums, downloads: ["shared"]).map(\.id), ["browse:older"])
    preferences.filter = .favorites
    XCTAssertEqual(preferences.selectAlbums(library.albums, favorites: ["browse:newer"]).map(\.id), ["browse:newer"])
    XCTAssertTrue(preferences.selectAlbums(library.albums, query: "Absent", favorites: ["browse:newer"]).isEmpty)
    XCTAssertEqual(try JSONDecoder().decode(LibraryAlbumPreferences.self, from: JSONEncoder().encode(preferences)), preferences)
  }
  func testAlbumFavoritesPersistAndOldCollectionStillDecodesWithoutYear() throws {
    let state = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: state) }
    let app = model(state)
    let album = page("saved", songs: [song("track")])
    app.musicLibrary.add(album, songs: album.songs)
    let collection = try XCTUnwrap(app.musicLibrary.albums.first)
    app.toggleMusicLibraryCollectionFavorite(collection)
    app.settings.libraryAlbumPreferences = LibraryAlbumPreferences(grid: false, filter: .favorites, sort: .year, descending: true)
    app.save()
    XCTAssertEqual(model(state).musicLibrary.favoriteCollectionIDs, [collection.id])
    XCTAssertEqual(model(state).settings.libraryAlbumPreferences, app.settings.libraryAlbumPreferences)
    var legacy = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(collection)) as? [String: Any])
    legacy.removeValue(forKey: "releaseYear")
    XCTAssertNil(try JSONDecoder().decode(LibraryCollectionRecord.self, from: JSONSerialization.data(withJSONObject: legacy)).releaseYear)
    app.removeFromMusicLibrary(collection)
    XCTAssertTrue(model(state).musicLibrary.favoriteCollectionIDs?.isEmpty == true)
  }

  func testPlaylistProjectionUnifiesSourcesByIdentityAndKeepsNamesakesSeparate() throws {
    var library = MusicLibrary()
    var saved = page("VLshared", songs: [song("recording")])
    saved.kind = .playlist
    library.add(saved, songs: saved.songs)
    let first = UserPlaylist(id: UUID(), name: "Same title", songs: [song("one")])
    let second = UserPlaylist(id: UUID(), name: "Same title", songs: [song("two")])
    let remote = AccountPlaylist(id: "shared", title: "Same title", subtitle: "", thumbnailURL: nil)
    let rows = LibraryPlaylistEntry.merged(library: library, local: [first, second], account: [remote], favorites: [song("favorite")])
    XCTAssertEqual(rows.count, 4)
    XCTAssertEqual(rows.filter { $0.id == "VLshared" }.count, 1)
    XCTAssertEqual(Set(rows.map(\.id)).count, 4)
    XCTAssertEqual(rows.first?.id, LibraryPlaylistEntry.favoritesID)
    let accountFavorites = AccountPlaylist(id: "LL", title: "Liked Music", subtitle: "", thumbnailURL: nil)
    let synced = LibraryPlaylistEntry.merged(library: library, local: [], account: [accountFavorites], favorites: [])
    XCTAssertEqual(synced.filter(\.isFavorites).count, 1)
    XCTAssertFalse(synced.contains { $0.id == LibraryPlaylistEntry.favoritesID })
  }

  func testPlaylistFiltersUseExactFavoritesAndDownloadsAcrossSourcesAndKeepFavoritesFirst() throws {
    var library = MusicLibrary()
    var saved = page("VLsaved", songs: [song("downloaded")])
    saved.kind = .playlist
    library.add(saved, songs: saved.songs, at: Date(timeIntervalSince1970: 1))
    let a = UserPlaylist(id: UUID(), name: "Alpha", songs: [song("same-title-other-version")], addedAt: Date(timeIntervalSince1970: 10))
    let z = UserPlaylist(id: UUID(), name: "Zulu", songs: [song("downloaded")], addedAt: Date(timeIntervalSince1970: 20))
    let account = AccountPlaylist(id: "account", title: "Remote", subtitle: "", thumbnailURL: nil)
    let rows = LibraryPlaylistEntry.merged(library: library, local: [a, z], account: [account], favorites: [song("favorite")])
    var preferences = LibraryPlaylistPreferences()
    func selected(_ prefs: LibraryPlaylistPreferences, query: String = "") -> [String] {
      prefs.selectPlaylists(rows, query: query, favorites: [LibraryPlaylistEntry.localID(a.id)],
        downloadedSongIDs: ["downloaded"], downloadedCollectionIDs: ["VLaccount"], library: library).map(\.id)
    }
    XCTAssertEqual(selected(preferences), [LibraryPlaylistEntry.favoritesID, LibraryPlaylistEntry.localID(a.id), "VLsaved", "VLaccount", LibraryPlaylistEntry.localID(z.id)])
    preferences.select(.title)
    XCTAssertEqual(selected(preferences).first, LibraryPlaylistEntry.favoritesID)
    XCTAssertEqual(selected(preferences).dropFirst().first, LibraryPlaylistEntry.localID(z.id))
    preferences.filter = .favorites
    XCTAssertEqual(Set(selected(preferences)), [LibraryPlaylistEntry.favoritesID, LibraryPlaylistEntry.localID(a.id)])
    preferences.filter = .downloaded
    XCTAssertEqual(Set(selected(preferences)), ["VLsaved", "VLaccount", LibraryPlaylistEntry.localID(z.id)])
    XCTAssertTrue(selected(preferences, query: " Alpha ").isEmpty)
    preferences.filter = .all
    preferences.select(.dateAdded)
    XCTAssertEqual(selected(preferences).prefix(3), [LibraryPlaylistEntry.favoritesID, LibraryPlaylistEntry.localID(z.id), LibraryPlaylistEntry.localID(a.id)])
  }

  func testLocalPlaylistEditsAndDeletionNeverRemoveLibraryDownloadsOrOtherPlaylists() throws {
    let state = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: state) }
    let app = model(state)
    let exact = song("exact", album: "Album")
    let alternate = song("alternate-version", album: "Album")
    app.addToMusicLibrary(exact)
    app.downloads = [DownloadRecord(song: exact, fileName: "exact.m4a", downloadedAt: .now)]
    app.createPlaylist(named: "Target", songs: [exact, alternate], appearance: PlaylistAppearance(description: "My description", artworkFile: "retained.jpg", style: nil))
    app.createPlaylist(named: "Unchanged", songs: [exact])
    let target = try XCTUnwrap(app.playlists.first)
    let other = try XCTUnwrap(app.playlists.last)
    let id = target.id
    let addedAt = try XCTUnwrap(target.addedAt)
    app.toggleMusicLibraryCollectionFavorite(id: LibraryPlaylistEntry.localID(id))
    XCTAssertTrue(app.togglePinnedPlaylist(LibraryPlaylistEntry.localID(id)))
    app.renamePlaylist(id, title: "  Renamed  ")
    XCTAssertEqual(model(state).playlists.first?.name, "Renamed")
    app.renamePlaylist(id, title: "  ")
    app.remove(exact.id, from: id)
    XCTAssertEqual(model(state).playlists.first?.songs.map(\.id), [alternate.id])
    XCTAssertTrue(app.musicLibrary.contains(exact.id))
    XCTAssertEqual(app.downloads.first?.song.id, exact.id)
    app.updatePlaylist(id, title: " Edited ", songs: [alternate, exact, alternate])
    let restored = model(state)
    XCTAssertEqual(restored.playlists.first?.songs.map(\.id), [alternate.id, exact.id])
    XCTAssertEqual(restored.playlists.first?.name, "Edited")
    XCTAssertEqual(restored.playlists.first?.appearance, target.appearance)
    XCTAssertEqual(restored.playlists.first?.addedAt, addedAt)
    XCTAssertEqual(restored.playlists.last, other)
    app.updatePlaylist(id, title: "Edited", songs: [alternate, exact], appearance: PlaylistAppearance(description: "Updated description", style: 2))
    XCTAssertEqual(model(state).playlists.first?.appearance?.description, "Updated description")
    XCTAssertEqual(model(state).playlists.first?.appearance?.style, 2)
    XCTAssertNil(model(state).playlists.first?.appearance?.artworkFile)
    app.deletePlaylist(id)
    let deleted = model(state)
    XCTAssertEqual(deleted.playlists, [other])
    XCTAssertTrue(deleted.musicLibrary.contains(exact.id))
    XCTAssertEqual(deleted.downloads.first?.song.id, exact.id)
    XCTAssertFalse(deleted.musicLibrary.favoriteCollectionIDs?.contains(LibraryPlaylistEntry.localID(id)) == true)
    XCTAssertFalse(deleted.settings.pinnedPlaylists?.contains(LibraryPlaylistEntry.localID(id)) == true)
  }

  func testPlaylistPreferencesPersistAndLegacyPlaylistAndSettingsDecode() throws {
    let state = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: state) }
    let app = model(state)
    app.settings.libraryPlaylistPreferences = LibraryPlaylistPreferences(filter: .downloaded, sort: .dateAdded, descending: true)
    app.createPlaylist(named: "Older", songs: [song("old")])
    XCTAssertEqual(model(state).settings.libraryPlaylistPreferences, app.settings.libraryPlaylistPreferences)
    var legacy = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(app.playlists[0])) as? [String: Any])
    legacy.removeValue(forKey: "addedAt")
    legacy.removeValue(forKey: "appearance")
    let decoded = try JSONDecoder().decode(UserPlaylist.self, from: JSONSerialization.data(withJSONObject: legacy))
    XCTAssertNil(decoded.addedAt)
    XCTAssertNil(decoded.appearance)
    XCTAssertEqual(decoded.songs.map(\.id), ["old"])
    var settings = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(app.settings)) as? [String: Any])
    settings.removeValue(forKey: "libraryPlaylistPreferences")
    XCTAssertNil(try JSONDecoder().decode(Settings.self, from: JSONSerialization.data(withJSONObject: settings)).libraryPlaylistPreferences)
  }

}
