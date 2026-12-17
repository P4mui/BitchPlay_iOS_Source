import XCTest

@testable import BitchPlay

@MainActor
final class ListeningHistoryTests: XCTestCase {
  private func song(_ id: String = "song-a", artist: String = "The Weeknd", album: String? = nil)
    -> Song
  {
    Song(videoId: id, title: "Same title", artist: artist, durationText: "3:20", albumName: album)
  }

  func testAndroidRecorderSeparatesAudibleTimeFromPlayCount() {
    var recorder = ListeningRecorder()
    XCTAssertNil(recorder.sample(id: "a", durationMs: 200_000, nowMs: 0))
    for i in 1...25 {
      let sample = recorder.sample(id: "a", durationMs: 200_000, nowMs: Int64(i * 5_000))
      XCTAssertEqual(sample?.milliseconds, 5_000)
      XCTAssertEqual(sample?.countsAsPlay, i == 20)
    }

    XCTAssertEqual(
      recorder.sample(id: "a", durationMs: 200_000, nowMs: 130_000)?.milliseconds, 5_000)
    recorder.stopped()
    XCTAssertNil(recorder.sample(id: "a", durationMs: 200_000, nowMs: 9_000_000))
    XCTAssertEqual(
      recorder.sample(id: "a", durationMs: 200_000, nowMs: 9_005_000)?.milliseconds, 5_000)
    XCTAssertNil(recorder.sample(id: "b", durationMs: 200_000, nowMs: 9_010_000))
  }

  func testFloorCeilingClockRegressionAndDelayedTickMatchAndroid() {
    for (duration, threshold) in [(Int64(0), 30_000), (20_000, 30_000), (900_000, 240_000)] {
      var recorder = ListeningRecorder()
      XCTAssertNil(recorder.sample(id: "a", durationMs: duration, nowMs: 0))
      for i in 1...(threshold / 5_000) {
        XCTAssertEqual(
          recorder.sample(id: "a", durationMs: duration, nowMs: Int64(i * 5_000))?.countsAsPlay,
          i * 5_000 == threshold)
      }
    }
    var recorder = ListeningRecorder()
    XCTAssertNil(recorder.sample(id: "a", durationMs: 0, nowMs: 10_000))
    XCTAssertNil(recorder.sample(id: "a", durationMs: 0, nowMs: 9_000))
    XCTAssertEqual(recorder.sample(id: "a", durationMs: 0, nowMs: 100_000)?.milliseconds, 8_000)
  }

  func testMonthlyBucketsUseLocalCalendarAndKeepRecordingIdentity() {
    let history = ListeningHistory()
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(secondsFromGMT: 2 * 3600)!
    let october = ISO8601DateFormatter().date(from: "2026-09-30T23:15:00Z")!
    let september = october.addingTimeInterval(-7200)
    let lastYear = ISO8601DateFormatter().date(from: "2025-12-30T23:15:00Z")!
    let sample = ListeningRecorder.Contribution(milliseconds: 5_000, countsAsPlay: true)
    history.record(
      song("a", artist: "Cheema Y & Gur Sidhu", album: "Greatest Hits"),
      contribution: sample, at: october, calendar: calendar)
    history.record(
      song("b", artist: "Florence and the Machine", album: "Greatest Hits"),
      contribution: sample, at: september, calendar: calendar)
    history.record(song("a"), contribution: sample, at: lastYear, calendar: calendar)
    let month = history.summary(.thisMonth, now: october, calendar: calendar)
    XCTAssertEqual(month.tracks.map(\.id), ["a"])
    XCTAssertEqual(month.artists.map(\.title), ["Cheema Y"])
    XCTAssertEqual(month.days, ["2026-10-01": 5_000])
    XCTAssertEqual(month.hours[1], 5_000)
    let year = history.summary(.thisYear, now: october, calendar: calendar)
    XCTAssertEqual(year.milliseconds, 10_000)
    XCTAssertEqual(year.albums.count, 2)
    XCTAssertEqual(history.summary(.allTime).milliseconds, 15_000)
    XCTAssertEqual(history.summary(.allTime).plays, 3)
    XCTAssertEqual(history.summary(.allTime).tracks.count, 2)
  }

  func testPartialListensRankByTimeAndLateMetadataFillsTheSameTrack() {
    let history = ListeningHistory()
    history.record(song("a"), contribution: .init(milliseconds: 8_000, countsAsPlay: false))
    var enriched = song("a", album: "After Hours")
    enriched.albumBrowseId = "album-a"
    enriched.artistBrowseId = "artist-a"
    history.record(enriched, contribution: .init(milliseconds: 8_000, countsAsPlay: false))
    history.record(song("b"), contribution: .init(milliseconds: 5_000, countsAsPlay: true))
    let summary = history.summary()
    XCTAssertEqual(summary.tracks.map(\.id), ["a", "b"])
    XCTAssertEqual(summary.tracks[0].song.albumBrowseId, "album-a")
    XCTAssertEqual(summary.albums.first?.milliseconds, 8_000)
    XCTAssertEqual(summary.artists.first?.milliseconds, 21_000)
    XCTAssertEqual(summary.plays, 1)
    XCTAssertEqual(
      ListeningHistory.primaryArtist("Nick Cave and the Bad Seeds"), "Nick Cave and the Bad Seeds")
    XCTAssertEqual(ListeningHistory.primaryArtist("A feat. B"), "A")
    XCTAssertEqual(ListeningHistory.primaryArtist("A x B"), "A")
  }

  func testReplayUsesTheRequestedYearAndRanksByQualifiedPlaysWithStableTies() {
    let history = ListeningHistory()
    let date = Date(timeIntervalSince1970: 1_798_000_000)
    history.record(song("partial"), contribution: .init(milliseconds: 490_000, countsAsPlay: false), at: date)
    for (id, count, duration) in [("b", 2, 60_000), ("a", 2, 60_000), ("c", 1, 200_000)] {
      for _ in 0..<count {
        history.record(song(id), contribution: .init(milliseconds: Int64(duration), countsAsPlay: true), at: date)
      }
    }
    history.record(song("older"), contribution: .init(milliseconds: 50_000, countsAsPlay: true),
      at: date.addingTimeInterval(-365 * 86_400))
    let replay = history.replay()
    XCTAssertEqual(replay.playlist.map(\.id), ["a", "b", "c"])
    XCTAssertEqual(replay.summary.plays, 5)
    XCTAssertEqual(replay.summary.milliseconds, 930_000)
    XCTAssertEqual(replay.playlistID, history.replay(year: 2026).playlistID)
    XCTAssertNotEqual(replay.playlistID, history.replay(year: 2025).playlistID)
    XCTAssertEqual(history.replay(year: 2025).playlist.map(\.id), ["older"])
  }

  func testReplay2026StopsAtLocalMidnightWhileHistoryContinues() async throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: directory) }
    let history = ListeningHistory(directory: directory)
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "Europe/Paris"))
    let midnight = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-12-31T23:00:00Z"))
    let sample = ListeningRecorder.Contribution(milliseconds: 5_000, countsAsPlay: true)
    history.record(song("shared"), contribution: sample, at: midnight.addingTimeInterval(-1), calendar: calendar)
    history.record(song("shared"), contribution: sample, at: midnight, calendar: calendar)
    history.record(song("new"), contribution: sample, at: midnight.addingTimeInterval(5), calendar: calendar)
    history.flush()
    await history.waitForWrites()

    let restored = ListeningHistory(directory: directory)
    let replay = restored.replay(year: 2026)
    XCTAssertEqual(replay.summary.plays, 1)
    XCTAssertEqual(replay.summary.milliseconds, 5_000)
    XCTAssertEqual(replay.summary.days, ["2026-12-31": 5_000])
    XCTAssertEqual(replay.playlist.map(\.id), ["shared"])
    let january = restored.summary(.thisYear, now: midnight, calendar: calendar)
    XCTAssertEqual(january.plays, 2)
    XCTAssertEqual(january.milliseconds, 10_000)
    XCTAssertEqual(restored.summary(.allTime).plays, 3)
  }

  func testRecorderPauseExcludesSilenceAndKeepsTheSameQualifiedPlay() {
    var recorder = ListeningRecorder()
    XCTAssertNil(recorder.sample(id: "a", durationMs: 60_000, nowMs: 0))
    for step in 1...4 {
      XCTAssertFalse(recorder.sample(id: "a", durationMs: 60_000, nowMs: Int64(step) * 5_000)!.countsAsPlay)
    }
    recorder.paused()
    XCTAssertNil(recorder.sample(id: "a", durationMs: 60_000, nowMs: 60_000))
    XCTAssertEqual(recorder.sample(id: "a", durationMs: 60_000, nowMs: 65_000)?.countsAsPlay, false)
    XCTAssertEqual(recorder.sample(id: "a", durationMs: 60_000, nowMs: 70_000)?.countsAsPlay, true)
    recorder.paused()
    XCTAssertNil(recorder.sample(id: "a", durationMs: 60_000, nowMs: 80_000))
    XCTAssertEqual(recorder.sample(id: "a", durationMs: 60_000, nowMs: 85_000)?.countsAsPlay, false)
  }

  func testReplayUsesAvailableListeningTimeUntilTheFirstQualifiedPlay() {
    let history = ListeningHistory()
    let date = Date(timeIntervalSince1970: 1_798_000_000)
    XCTAssertTrue(history.replay().playlist.isEmpty)
    history.record(song("brief"), contribution: .init(milliseconds: 5_000, countsAsPlay: false), at: date)
    history.record(song("longer"), contribution: .init(milliseconds: 19_000, countsAsPlay: false), at: date)
    let replay = history.replay()
    XCTAssertEqual(replay.playlist.map(\.id), ["longer", "brief"])
    XCTAssertFalse(replay.hasQualifiedPlays)
    XCTAssertEqual(replay.summary.plays, 0)
  }

  func testPeakMonthUsesThatMonthsTrackInsteadOfTheAnnualLeader() {
    let history = ListeningHistory()
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(secondsFromGMT: 0)!
    let start = calendar.date(from: DateComponents(year: 2026, month: 8, day: 1))!
    let peak = calendar.date(from: DateComponents(year: 2026, month: 11, day: 1))!
    history.record(song("annual"), contribution: .init(milliseconds: 60_000, countsAsPlay: true),
      at: start, calendar: calendar)
    history.record(song("annual"), contribution: .init(milliseconds: 30_000, countsAsPlay: true),
      at: start, calendar: calendar)
    history.record(song("november"), contribution: .init(milliseconds: 160_000, countsAsPlay: true),
      at: peak, calendar: calendar)
    let replay = history.replay()
    XCTAssertEqual(replay.playlist.first?.id, "annual")
    XCTAssertEqual(replay.peakMonth, 11)
    XCTAssertEqual(replay.peakMonthTrack?.id, "november")
  }

  func testReplayAlbumsAggregateTrackTimeWithoutTreatingTracksAsFullAlbumPlays() {
    let history = ListeningHistory()
    let date = Date(timeIntervalSince1970: 1_798_000_000)
    var title = song("popular", artist: "Artist", album: "Single")
    title.albumBrowseId = "single"
    var albumTrack = song("album-track-one", artist: "Artist", album: "Album")
    albumTrack.albumBrowseId = "album"
    var collaboration = song("album-track-two", artist: "Other Artist & Artist", album: "Album")
    collaboration.title = "Another track on the album"
    collaboration.albumBrowseId = "album"
    for _ in 0..<4 {
      history.record(title, contribution: .init(milliseconds: 25_000, countsAsPlay: true), at: date)
    }
    history.record(albumTrack, contribution: .init(milliseconds: 61_000, countsAsPlay: false), at: date)
    history.record(collaboration, contribution: .init(milliseconds: 60_000, countsAsPlay: false), at: date)
    var sameSongDifferentID = song("popular-edit", artist: "Artist", album: "Single")
    sameSongDifferentID.albumBrowseId = "single"
    history.record(sameSongDifferentID, contribution: .init(milliseconds: 60_000, countsAsPlay: true), at: date)
    let replay = history.replay()
    XCTAssertEqual(replay.playlist.first?.id, "popular")
    XCTAssertEqual(replay.albums.map(\.id), ["album"])
    XCTAssertEqual(replay.albums.first?.trackCount, 2)
    XCTAssertEqual(replay.albums.first?.milliseconds, 121_000)
  }

  func testFlushPersistsAggregatesAndKeepsOnlyThirtySixMonths() async throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: directory) }
    let history = ListeningHistory(directory: directory)
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(secondsFromGMT: 0)!
    let start = ISO8601DateFormatter().date(from: "2023-01-15T12:00:00Z")!
    for i in 0..<40 {
      let date = calendar.date(byAdding: .month, value: i, to: start)!
      history.record(
        song(), contribution: .init(milliseconds: 5_000, countsAsPlay: i == 39),
        at: date, calendar: calendar)
    }
    history.flush()
    await history.waitForWrites()
    let restored = ListeningHistory(directory: directory)
    XCTAssertEqual(restored.months.count, 36)
    XCTAssertEqual(restored.months.keys.min(), "2023-05")
    XCTAssertEqual(restored.summary(.allTime).milliseconds, 180_000)
    XCTAssertEqual(restored.summary(.allTime).plays, 1)
  }
}
