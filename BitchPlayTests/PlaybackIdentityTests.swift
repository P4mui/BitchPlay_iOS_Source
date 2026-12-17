import AVFoundation
import MediaPlayer
import XCTest

@testable import BitchPlay

@MainActor
final class PlaybackIdentityTests: XCTestCase {
  func testScriptCacheMigratesLargeLegacyEntriesWithoutChangingSettings() throws {
    let suite = "script-cache-" + UUID().uuidString
    let defaults = UserDefaults(suiteName: suite)!
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
    defer {
      defaults.removePersistentDomain(forName: suite)
      try? FileManager.default.removeItem(at: root)
    }
    defaults.set(2, forKey: "sound_pitch")
    defaults.set("preserved", forKey: "yt_test_session")
    for key in ["orphan", "first", "second", "third"] {
      defaults.set(String(repeating: key, count: 100_000), forKey: "audio_script_" + key)
    }
    defaults.set(["first", "second", "third"], forKey: "audio_script_keys")
    let cache = PlayerScriptFileCache(root: root, defaults: defaults)
    XCTAssertEqual(cache.read("third"), String(repeating: "third", count: 100_000))
    XCTAssertNil(cache.read("orphan"))
    XCTAssertFalse(defaults.dictionaryRepresentation().keys.contains { $0.hasPrefix("audio_script_") })
    XCTAssertEqual(defaults.integer(forKey: "sound_pitch"), 2)
    XCTAssertEqual(defaults.string(forKey: "yt_test_session"), "preserved")
    XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: root.path).count, 3)
  }

  func testScriptCacheBoundsSizeAndRetainsOnlyThreeFiles() throws {
    let suite = "script-cache-" + UUID().uuidString
    let defaults = UserDefaults(suiteName: suite)!
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
    defer {
      defaults.removePersistentDomain(forName: suite)
      try? FileManager.default.removeItem(at: root)
    }
    let cache = PlayerScriptFileCache(root: root, defaults: defaults, limit: 128)
    for key in ["first", "second", "third", "../../outside"] {
      XCTAssertTrue(cache.write(key, value: key))
      let files = try FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)
      let current = try XCTUnwrap(files.first { (try? String(contentsOf: $0, encoding: .utf8)) == key })
      try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: Double(files.count))], ofItemAtPath: current.path)
    }
    XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: root.path).count, 3)
    XCTAssertEqual(cache.read("../../outside"), "../../outside")
    XCTAssertFalse(cache.write("huge", value: String(repeating: "x", count: 129)))
    XCTAssertTrue(cache.write("../../outside", value: nil))
    XCTAssertNil(cache.read("../../outside"))
    XCTAssertTrue(cache.write("broken", value: "valid"))
    let files = try FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)
    let broken = files.first { (try? String(contentsOf: $0, encoding: .utf8)) == "valid" }!
    try Data([0xff, 0xfe]).write(to: broken)
    XCTAssertNil(cache.read("broken"))
  }

  private func gaplessFiles(rates: [Double], seconds: Double) throws -> (URL, [Song]) {
    let name = "gapless-" + UUID().uuidString
    let folder = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
      .appendingPathComponent(name, isDirectory: true)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    var songs: [Song] = []
    for (index, rate) in rates.enumerated() {
      let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 2)!
      let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(rate * seconds))!
      buffer.frameLength = buffer.frameCapacity
      for channel in 0..<2 {
        for frame in 0..<Int(buffer.frameLength) {
          buffer.floatChannelData![channel][frame] = Float(0.25 * sin(2 * .pi * Double(440 + index * 220) * Double(frame) / rate))
        }
      }
      let filename = String(index) + ".caf"
      try AVAudioFile(forWriting: folder.appendingPathComponent(filename), settings: format.settings).write(from: buffer)
      songs.append(Song(videoId: name + "-" + String(index), title: "Part " + String(index),
        artist: "Gapless audit", localFile: name + "/" + filename))
    }
    return (folder, songs)
  }
  func testPausedLyricSeekSurvivesLoadingARecordingWithoutCatalogDuration() async throws {
    let (folder, songs) = try gaplessFiles(rates: [44100], seconds: 5)
    let player = PlayerModel(scrobblePreferences: nil, hapticsPreferences: nil, soundPreferences: nil)
    defer {
      player.stop()
      try? FileManager.default.removeItem(at: folder)
    }

    player.play(songs[0], context: songs)
    player.pause()
    XCTAssertEqual(player.duration, 0)
    player.seek(1)
    player.seek(3)

    let deadline = ContinuousClock.now.advanced(by: .seconds(8))
    while player.loadState != .ready && ContinuousClock.now < deadline {
      try await Task.sleep(for: .milliseconds(20))
    }
    XCTAssertEqual(player.loadState, .ready)
    XCTAssertFalse(player.isPlaying)
    XCTAssertEqual(player.duration, 5, accuracy: 0.01)
    XCTAssertEqual(player.position, 3, accuracy: 0.01)
  }

  private func assertGaplessSamples(_ samples: [Float], rate: Double, end: Double, startSeconds: Double = 0.4,
    file: StaticString = #filePath, line: UInt = #line) {
    let start = Int(rate * startSeconds)
    let finish = min(samples.count, Int(rate * end))
    XCTAssertGreaterThan(finish, start, file: file, line: line)
    guard finish > start else { return }
    var longestSilence = 0
    var silenceEnd = start
    var run = 0
    var minimumRMS = Double.greatestFiniteMagnitude
    for frame in start..<finish {
      run = abs(samples[frame]) < 0.00001 ? run + 1 : 0
      if run > longestSilence {
        longestSilence = run
        silenceEnd = frame + 1
      }
    }
    for offset in stride(from: start, to: max(start, finish - 256), by: 128) {
      let power = samples[offset..<offset + 256].reduce(0.0) { $0 + Double($1) * Double($1) } / 256
      minimumRMS = min(minimumRMS, sqrt(power))
    }
    print("GAPLESS_CAPTURE max_silence_ms=\(Double(longestSilence) / rate * 1000) silence_start=\(Double(silenceEnd - longestSilence) / rate) min_256_frame_rms=\(minimumRMS)")
    XCTAssertLessThan(Double(longestSilence) / rate, 0.002, file: file, line: line)
    XCTAssertGreaterThan(minimumRMS, 0.03, file: file, line: line)
  }
  func testDownloadedAlbumHasNoInsertedSilenceAcrossMixedSampleRates() async throws {
    let (folder, songs) = try gaplessFiles(rates: [44100, 48000, 44100], seconds: 1.2)
    defer { try? FileManager.default.removeItem(at: folder) }
    let player = PlayerModel(scrobblePreferences: nil, hapticsPreferences: nil, soundPreferences: nil,
      preferredSong: { _ in throw URLError(.notConnectedToInternet) })
    player.autoplay = false
    let result = try await player.captureGaplessQueueForAudit(songs: songs, seconds: 3.2)
    XCTAssertEqual(result.playedIDs, songs.map(\.id))
    XCTAssertTrue(result.queuedAhead)
    XCTAssertGreaterThan(result.position, 0.5)
    XCTAssertLessThan(result.position, 1.1)
    print("GAPLESS_CAPTURE host_gaps_seconds=\(result.captureGaps.map { [Double($0.lowerBound) / result.rate, Double($0.upperBound) / result.rate] })")
    assertGaplessSamples(result.samples, rate: result.rate, end: 3.0)
  }
  func testChangingUpcomingEntryDoesNotPlayThePreviouslyPreparedRecording() async throws {
    let (folder, songs) = try gaplessFiles(rates: [44100, 44100, 48000], seconds: 1.2)
    defer { try? FileManager.default.removeItem(at: folder) }
    let player = PlayerModel(scrobblePreferences: nil, hapticsPreferences: nil, soundPreferences: nil,
      preferredSong: { $0 })
    player.autoplay = false
    let result = try await player.captureGaplessQueueForAudit(songs: songs, seconds: 2.1,
      alterAfter: 0.5, alteration: { $0.removeQueueEntry(1) })
    XCTAssertEqual(result.playedIDs, [songs[0].id, songs[2].id])
    let from = Int(result.rate * 1.6), until = min(result.samples.count, Int(result.rate * 2.0))
    let crossings = (from + 1..<until).filter { result.samples[$0 - 1] <= 0 && result.samples[$0] > 0 }.count
    XCTAssertEqual(Double(crossings) / (Double(until - from) / result.rate), 880, accuracy: 12)
    assertGaplessSamples(result.samples, rate: result.rate, end: 2.0)
  }
  func testPreparedNetworkRecordingStartsWithoutAnAddedGap() async throws {
    let (folder, local) = try gaplessFiles(rates: [48000, 44100], seconds: 1.4)
    defer { try? FileManager.default.removeItem(at: folder) }
    let requests = GaplessPreparationProbe()
    let incoming = Song(videoId: "prefetch-" + UUID().uuidString, title: "Prepared network recording", artist: "Gapless audit")
    let player = PlayerModel(scrobblePreferences: nil, hapticsPreferences: nil, soundPreferences: nil,
      upcomingAudioRequest: { _ in
        await requests.record()
        try await Task.sleep(for: .milliseconds(100))
        let temporary = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".caf")
        try FileManager.default.copyItem(at: folder.appendingPathComponent("1.caf"), to: temporary)
        return temporary
      }, preferredSong: { $0 })
    player.autoplay = false
    let result = try await player.captureGaplessQueueForAudit(songs: [local[0], incoming], seconds: 2.4)
    let count = await requests.count
    XCTAssertEqual(count, 1)
    XCTAssertEqual(result.playedIDs, [local[0].id, incoming.id])
    XCTAssertTrue(result.queuedAhead)
    assertGaplessSamples(result.samples, rate: result.rate, end: 2.2)
  }
  func testGaplessSchedulingTracksAChangeOfPitchAndSpeedBeforeTheBoundary() async throws {
    let (folder, songs) = try gaplessFiles(rates: [44100, 48000, 44100], seconds: 1.2)
    defer { try? FileManager.default.removeItem(at: folder) }
    let player = PlayerModel(scrobblePreferences: nil, hapticsPreferences: nil, soundPreferences: nil,
      preferredSong: { $0 })
    player.autoplay = false
    let result = try await player.captureGaplessQueueForAudit(songs: songs, seconds: 2.7,
      alterAfter: 0.5, alteration: { $0.speed = 1.2; $0.pitch = 1 })
    XCTAssertEqual(result.playedIDs, songs.map(\.id))
    XCTAssertLessThan(result.position, result.duration)
    assertGaplessSamples(result.samples, rate: result.rate, end: 2.5, startSeconds: 0.8)
  }
  func testPausingCancelsTheScheduledNextStartUntilPlaybackResumes() async throws {
    let (folder, songs) = try gaplessFiles(rates: [44100, 48000], seconds: 1.2)
    defer { try? FileManager.default.removeItem(at: folder) }
    let player = PlayerModel(scrobblePreferences: nil, hapticsPreferences: nil, soundPreferences: nil,
      preferredSong: { $0 })
    player.autoplay = false
    let result = try await player.captureGaplessQueueForAudit(songs: songs, seconds: 2.4,
      alterAfter: 0.5, alteration: { model in
        model.pause()
        Task { @MainActor in
          try await Task.sleep(for: .milliseconds(300))
          model.resume()
        }
      })
    XCTAssertEqual(result.playedIDs, songs.map(\.id))
    assertGaplessSamples(result.samples, rate: result.rate, end: 2.2, startSeconds: 1.0)
  }
  func testRepeatOneUsesThePreparedAudioWithoutRestartingTheGraph() async throws {
    let (folder, songs) = try gaplessFiles(rates: [48000], seconds: 1.2)
    defer { try? FileManager.default.removeItem(at: folder) }
    let player = PlayerModel(scrobblePreferences: nil, hapticsPreferences: nil, soundPreferences: nil,
      preferredSong: { $0 })
    player.autoplay = false
    player.repeatMode = 1
    let result = try await player.captureGaplessQueueForAudit(songs: songs, seconds: 3.1)
    XCTAssertEqual(result.playedIDs, [songs[0].id])
    XCTAssertTrue(result.queuedAhead)
    XCTAssertLessThan(result.position, 1.0)
    assertGaplessSamples(result.samples, rate: result.rate, end: 2.9)
  }

  func testUpcomingFailureIsHiddenUntilThatRecordingsTurn() async throws {
    let (folder, local) = try gaplessFiles(rates: [44100], seconds: 1.4)
    defer { try? FileManager.default.removeItem(at: folder) }
    let requests = GaplessPreparationProbe()
    let next = Song(videoId: SourceTrackKey(sourceID: "gapless-tests", trackID: "missing").rawValue,
      title: "Unavailable next recording", artist: "Gapless audit")
    let player = PlayerModel(scrobblePreferences: nil, hapticsPreferences: nil, soundPreferences: nil,
      addonStream: { _ in throw URLError(.badServerResponse) },
      upcomingAudioRequest: { _ in await requests.record(); throw URLError(.badServerResponse) }, preferredSong: { $0 })
    player.autoplay = false
    defer { player.stop() }
    player.playQueue([local[0], next])
    let deadline = ContinuousClock.now.advanced(by: .seconds(2))
    while await requests.count == 0, ContinuousClock.now < deadline {
      try await Task.sleep(for: .milliseconds(10))
    }
    XCTAssertEqual(player.current?.id, local[0].id)
    XCTAssertEqual(player.loadState, .ready)
    XCTAssertTrue(player.isPlaying)
    let failureDeadline = ContinuousClock.now.advanced(by: .seconds(3))
    while ContinuousClock.now < failureDeadline {
      if case .failed = player.loadState { break }
      try await Task.sleep(for: .milliseconds(10))
    }
    XCTAssertEqual(player.current?.id, next.id)
    if case .failed = player.loadState {} else { XCTFail("The unavailable recording must report its failure at its turn") }
  }

  func testShuffleActionsActivateTheQueueModeForLibraryAlbumsAndSingles() async throws {
    try await withQueue { player, songs in
      for count in [1, songs.count] {
        let context = Array(songs.prefix(count))
        player.shuffle = false
        player.playShuffled(context, source: "Library")
        XCTAssertTrue(player.shuffle)
        XCTAssertEqual(Set(player.queue.map(\.id)), Set(context.map(\.id)))
        let page = DetailPage(browseId: "album-\(count)", title: "Album", subtitle: "", kind: .album,
          songs: context, sections: [])
        player.shuffle = false
        player.playCollection(page, shuffled: true)
        XCTAssertTrue(player.shuffle)
        XCTAssertEqual(Set(player.queue.map(\.id)), Set(context.map(\.id)))
        let selected = try XCTUnwrap(player.current?.id)
        player.shuffle = false
        XCTAssertEqual(player.current?.id, selected)
      }
    }
  }
  func testTurningOffShuffleRestoresTheSourceOrderAndLeavesTheCurrentRecordingAlone() async throws {
    try await withQueue { player, seeds in
      func track(_ id: String) -> Song {
        Song(videoId: id, title: id, artist: "Artist", localFile: seeds[0].localFile)
      }
      let album = ["Zulu", "Middle", "Alpha", "Last"].map(track)
      let continuation = ["Tail Z", "Tail A"].map(track)
      player.shuffle = true
      player.playQueue(album, start: 1, source: "An album")
      let currentEntry = player.current?.queueEntryID
      player.addToQueue(continuation, tier: .context, mixContext: true)
      player.moveQueueEntry(from: 1, to: player.queue.count - 1)
      player.addToQueue([track("Play next")], playNext: true)
      player.shuffle = false
      XCTAssertEqual(player.current?.queueEntryID, currentEntry)
      XCTAssertEqual(player.queue.map(\.id), ["Middle", "Play next", "Zulu", "Alpha", "Last", "Tail Z", "Tail A"])
    }
  }
  func testDownloadedRecordingPlaysWithoutConsultingAnOfflineEditionResolver() async throws {
    try await withQueue { _, seeds in
      let source = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        .appendingPathComponent(seeds[0].localFile!)
      let probe = OfflineEditionProbe()
      let player = PlayerModel(scrobblePreferences: nil, hapticsPreferences: nil, soundPreferences: nil,
        preferredSong: { try await probe.resolve($0) })
      defer { player.stop() }
      player.volume = 0
      let song = Song(videoId: "downloaded-original", title: "Downloaded recording", artist: "Artist",
        durationText: "0:08", musicVideoType: "MUSIC_VIDEO_TYPE_OMV")
      player.downloadedFile = { $0 == song.id ? source : nil }
      player.play(song, context: [song])
      try await Task.sleep(for: .milliseconds(300))
      XCTAssertEqual(player.loadState, .ready)
      XCTAssertTrue(player.isPlaybackEngineActive)
      XCTAssertEqual(player.current?.id, song.id)
      let requests = await probe.requests
      XCTAssertEqual(requests, 0, "A downloaded recording must not depend on a network edition lookup")
    }
  }

  func testDownloadedAlbumCanSkipAndRemainPausedWithoutEditionRequests() async throws {
    try await withQueue { _, seeds in
      let source = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        .appendingPathComponent(seeds[0].localFile!)
      let probe = OfflineEditionProbe()
      let player = PlayerModel(scrobblePreferences: nil, hapticsPreferences: nil, soundPreferences: nil,
        preferredSong: { try await probe.resolve($0) })
      defer { player.stop() }
      player.volume = 0
      let songs = (0..<4).map {
        Song(videoId: "offline-album-\($0)", title: "Downloaded \($0)", artist: "Artist",
          durationText: "0:08", musicVideoType: "MUSIC_VIDEO_TYPE_ATV")
      }
      player.downloadedFile = { id in songs.contains(where: { $0.id == id }) ? source : nil }
      player.playQueue(songs)
      for index in 0..<4 {
        let started = ContinuousClock.now
        let deadline = started.advanced(by: .seconds(3))
        while player.loadState == .resolving && ContinuousClock.now < deadline {
          try await Task.sleep(for: .milliseconds(10))
        }
        print("OFFLINE_SKIP_READY index=\(index) elapsed=\(started.duration(to: .now)) state=\(player.loadState)")
        XCTAssertEqual(player.current?.id, songs[index].id)
        XCTAssertEqual(player.loadState, .ready)
        XCTAssertTrue(player.isPlaybackEngineActive)
        if index != 3 { player.next() }
      }
      player.play(songs[0], context: songs)
      player.pause()
      try await Task.sleep(for: .milliseconds(150))
      XCTAssertEqual(player.loadState, .ready)
      XCTAssertFalse(player.isPlaybackEngineActive)
      XCTAssertFalse(player.playWhenReady)
      let requests = await probe.requests
      XCTAssertEqual(requests, 0)
    }
  }

  func testAdversarialPlaybackStressDoesNotLeaveTheEngineOrSelectionStuck() async throws {
    try await withQueue { _, seeds in
      let player = PlayerModel(scrobblePreferences: nil, hapticsPreferences: nil, soundPreferences: nil,
        preferredSong: { song in
          let delay = song.title.hasSuffix("7") ? 180 : 12
          try? await Task.sleep(for: .milliseconds(delay))
          return song
        })
      defer { player.stop() }
      player.volume = 0
      let songs = (0..<512).map { number in
        let value = seeds[number % seeds.count]
        return Song(videoId: "adversarial-\(number)", title: "Stress \(number)", artist: value.artist,
          durationText: value.durationText, localFile: value.localFile)
      }
      var maximumCall = Duration.zero
      var largestGap = Duration.zero
      var sampled = ContinuousClock.now
      let heartbeat = Task { @MainActor in
        while !Task.isCancelled {
          try? await Task.sleep(for: .milliseconds(10))
          let now = ContinuousClock.now
          largestGap = max(largestGap, sampled.duration(to: now))
          sampled = now
        }
      }
      defer { heartbeat.cancel() }
      for step in 0..<1_200 {
        let start = ContinuousClock.now
        switch step % 12 {
        case 0, 1, 9:
          player.play(songs[(step * 73) % songs.count], context: songs)
        case 2: player.next()
        case 3: player.previous()
        case 4: player.pause()
        case 5: player.resume()
        case 6: player.seek(Double(step % 7))
        case 7:
          player.pitch = (step % 3) - 1
          player.speed = step % 2 == 0 ? 1 : 1.25
          player.effects = step % 24 == 7 ? ["echo", "reverb", "eightd"] : []
        case 8: player.setAppInBackground(true)
        case 10: player.setAppInBackground(false)
        default:
          player.simulateEngineConfigurationChangeForAudit()
        }
        maximumCall = max(maximumCall, start.duration(to: .now))
        if step % 100 == 0 {
          print("ADVERSARIAL_STRESS step=\(step) maximumCall=\(maximumCall) maximumMainActorGap=\(largestGap)")
        }
        try await Task.sleep(for: .milliseconds([2, 8, 25, 45][step % 4]))
      }
      player.setAppInBackground(false)
      player.resetSound()
      let final = songs[73]
      player.play(final, context: songs)
      let deadline = ContinuousClock.now.advanced(by: .seconds(5))
      while player.loadState != .ready && ContinuousClock.now < deadline {
        try await Task.sleep(for: .milliseconds(20))
      }
      XCTAssertEqual(player.current?.id, final.id)
      XCTAssertEqual(player.loadState, .ready)
      XCTAssertTrue(player.isPlaybackEngineActive)
      try await Task.sleep(for: .milliseconds(250))
      XCTAssertGreaterThan(player.position, 0)
      print("ADVERSARIAL_STRESS completed=1200 maximumCall=\(maximumCall) maximumMainActorGap=\(largestGap)")
      XCTAssertLessThan(maximumCall, .seconds(1))
      XCTAssertLessThan(largestGap, .seconds(1))
    }
  }

  func testRapidSelectionsAtNaturalEndsNeverLeaveCompletionCallbacksStuck() async throws {
    try await withQueue { player, songs in
      player.volume = 0
      player.autoplay = false
      for step in 0..<80 {
        player.play(songs[step % songs.count], context: songs)
        try await Task.sleep(for: .milliseconds(35))
        player.seek(max(0, player.duration - 0.025))
        try await Task.sleep(for: .milliseconds(step % 2 == 0 ? 10 : 40))
        if step % 3 == 0 { player.next() }
        else if step % 3 == 1 { player.pause(); player.resume() }
        else { player.previous() }
        if step % 10 == 0 { print("COMPLETION_STRESS step=\(step) state=\(player.loadState)") }
      }
      player.play(songs[1], context: songs)
      try await Task.sleep(for: .milliseconds(250))
      XCTAssertEqual(player.current?.id, songs[1].id)
      XCTAssertEqual(player.loadState, .ready)
      XCTAssertTrue(player.isPlaybackEngineActive)
      XCTAssertGreaterThan(player.position, 0)
      print("COMPLETION_STRESS completed=80 state=\(player.loadState)")
    }
  }

  func testCollectionPlaybackStartsBeforeASlowContinuationAndAppendsTheRemainingTracks() async throws {
    try await withQueue { player, songs in
      let page = DetailPage(browseId: "VL-slow-collection", title: "Slow collection", subtitle: "",
        kind: .playlist, songs: [songs[0], songs[1]], sections: [], continuation: "next")
      let continuation: @Sendable (String, DetailPage) async throws -> (songs: [Song], token: String?) = { _, _ in
        try await Task.sleep(for: .milliseconds(700))
        return ([songs[1], songs[2], songs[3]], nil)
      }
      let old = PlayerModel(scrobblePreferences: nil, hapticsPreferences: nil, soundPreferences: nil)
      let app = AppModel(stateURL: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
      old.volume = 0; player.volume = 0
      let previousPath = Task { old.playQueue(try await app.songsForCollection(page, continuation: continuation)) }
      defer { previousPath.cancel(); old.stop() }
      player.playCollection(page, continuation: continuation)
      XCTAssertEqual(player.current?.id, songs[0].id)
      try await Task.sleep(for: .milliseconds(300))
      XCTAssertNil(old.current, "The previous button action waits for every continuation before selecting any recording")
      XCTAssertTrue(player.isPlaybackEngineActive, "Already loaded tracks must play while the rest of the collection loads")
      try await Task.sleep(for: .milliseconds(550))
      XCTAssertEqual(player.queue.map(\.id), songs.map(\.id))
      XCTAssertEqual(player.current?.id, songs[0].id)
      XCTAssertTrue(player.isPlaybackEngineActive)
    }
  }

  func testCollectionPaginationCannotAppendToANewerSelection() async throws {
    try await withQueue { player, songs in
      let page = DetailPage(browseId: "VL-old", title: "Old collection", subtitle: "",
        kind: .playlist, songs: [songs[0]], sections: [], continuation: "next")
      player.playCollection(page) { _, _ in
        try? await Task.sleep(for: .milliseconds(200))
        return ([songs[1]], nil)
      }
      try await Task.sleep(for: .milliseconds(30))
      player.play(songs[2], context: [songs[2], songs[3]])
      try await Task.sleep(for: .milliseconds(300))
      XCTAssertEqual(player.queue.map(\.id), [songs[2].id, songs[3].id])
      XCTAssertEqual(player.current?.id, songs[2].id)
    }
  }

  func testCardPlayMenuStartsBeforeContinuationInsteadOfWaitingForEveryPage() async throws {
    try await withQueue { player, songs in
      let state = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
      defer { try? FileManager.default.removeItem(at: state) }
      let app = AppModel(stateURL: state, scrobblePreferences: nil, sessionIsSignedIn: { false })
      let page = DetailPage(browseId: "VL-card-menu", title: "Card", subtitle: "", kind: .playlist,
        songs: [songs[0], songs[1]], sections: [], continuation: "second-page")
      let target = CollectionActionTarget(id: page.browseId, title: page.title, subtitle: "", songs: [], page: page)
      let continuation: @Sendable (String, DetailPage) async throws -> (songs: [Song], token: String?) = { _, _ in
        try await Task.sleep(for: .milliseconds(700))
        return ([songs[2], songs[3]], nil)
      }
      let old = PlayerModel(scrobblePreferences: nil, hapticsPreferences: nil, soundPreferences: nil)
      old.volume = 0; player.volume = 0
      let previous = Task { old.playQueue(try await app.songsForActionTarget(target, continuation: continuation)) }
      defer { previous.cancel(); old.stop() }
      try await player.playCollection(target, app: app, continuation: continuation)
      XCTAssertEqual(player.current?.id, songs[0].id)
      try await Task.sleep(for: .milliseconds(300))
      XCTAssertNil(old.current)
      XCTAssertTrue(player.isPlaybackEngineActive)
      try await Task.sleep(for: .milliseconds(500))
      XCTAssertEqual(player.queue.map(\.id), songs.map(\.id))
      XCTAssertEqual(player.current?.id, songs[0].id)
    }
  }

  func testDelayedCardPlayMenuCannotReplaceANewerManualSelection() async throws {
    try await withQueue { player, songs in
      let state = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
      defer { try? FileManager.default.removeItem(at: state) }
      let app = AppModel(stateURL: state, scrobblePreferences: nil, detailRequest: { _ in
        try? await Task.sleep(for: .milliseconds(250))
        return DetailPage(browseId: "VL-delayed-card", title: "Card", subtitle: "", kind: .playlist,
          songs: [songs[0], songs[1]], sections: [])
      }, sessionIsSignedIn: { false })
      let target = CollectionActionTarget(id: "card", title: "Card", subtitle: "", songs: [], browseID: "VL-delayed-card")
      let pending = Task { try await player.playCollection(target, app: app) }
      try await Task.sleep(for: .milliseconds(30))
      player.play(songs[2], context: [songs[2], songs[3]])
      do { try await pending.value; XCTFail("An obsolete card request must be cancelled") }
      catch is CancellationError {} catch { XCTFail("Unexpected error: \(error)") }
      XCTAssertEqual(player.current?.id, songs[2].id)
      XCTAssertEqual(player.queue.map(\.id), [songs[2].id, songs[3].id])
    }
  }

  func testFailedCollectionContinuationDoesNotStopItsAlreadyPlayableFirstPage() async throws {
    try await withQueue { player, songs in
      let page = DetailPage(browseId: "VL-offline-next", title: "Partial collection", subtitle: "",
        kind: .playlist, songs: [songs[0]], sections: [], continuation: "next")
      player.playCollection(page) { _, _ in throw URLError(.timedOut) }
      try await Task.sleep(for: .milliseconds(300))
      XCTAssertEqual(player.current?.id, songs[0].id)
      XCTAssertEqual(player.loadState, .ready)
      XCTAssertTrue(player.isPlaybackEngineActive)
    }
  }

  func testBackgroundSelectionCompletesWithoutOverridingAnExplicitPause() async throws {
    try await withQueue { _, songs in
      for pauses in [false, true] {
        let player = PlayerModel(scrobblePreferences: nil, hapticsPreferences: nil, soundPreferences: nil,
          preferredSong: { song in try await Task.sleep(for: .milliseconds(180)); return song })
        defer { player.stop() }
        player.play(songs[0], context: songs)
        player.setAppInBackground(true)
        if pauses { player.pause() }
        try await Task.sleep(for: .milliseconds(450))
        XCTAssertEqual(player.current?.id, songs[0].id)
        XCTAssertEqual(player.loadState, .ready)
        XCTAssertEqual(player.playWhenReady, !pauses)
        XCTAssertEqual(player.isPlaybackEngineActive, !pauses)
        player.setAppInBackground(false)
        XCTAssertEqual(player.playWhenReady, !pauses)
      }
    }
  }

  func testSkippingDuringABackgroundLoadCannotStartTheCancelledRecording() async throws {
    try await withQueue { _, songs in
      let player = PlayerModel(scrobblePreferences: nil, hapticsPreferences: nil, soundPreferences: nil,
        preferredSong: { song in try await Task.sleep(for: .milliseconds(200)); return song })
      defer { player.stop() }
      player.play(songs[0], context: songs)
      try await Task.sleep(for: .milliseconds(30))
      player.setAppInBackground(true)
      player.next()
      try await Task.sleep(for: .milliseconds(500))
      XCTAssertEqual(player.current?.id, songs[1].id)
      XCTAssertEqual(player.loadState, .ready)
      XCTAssertTrue(player.playWhenReady)
      XCTAssertTrue(player.isPlaybackEngineActive)
      XCTAssertGreaterThan(player.position, 0)
    }
  }

  func testRemovingTheLoadingQueueEntryKeepsTheRequestedPlayOrPauseState() async throws {
    try await withQueue { _, songs in
      for paused in [false, true] {
        let player = PlayerModel(scrobblePreferences: nil, hapticsPreferences: nil, soundPreferences: nil,
          preferredSong: { song in try await Task.sleep(for: .milliseconds(150)); return song })
        defer { player.stop() }
        player.play(songs[0], context: songs)
        if paused { player.pause() }
        XCTAssertFalse(player.isPlaybackEngineActive)
        player.removeQueueEntry(0)
        try await Task.sleep(for: .milliseconds(400))
        XCTAssertEqual(player.current?.id, songs[1].id)
        XCTAssertEqual(player.playWhenReady, !paused)
        XCTAssertEqual(player.isPlaybackEngineActive, !paused)
      }
    }
  }

  func testRepeatedTrackSelectionsKeepTheMainActorResponsiveUnderLargeQueuesAndEffects() async throws {
    try await withQueue { _, seeds in
      let player = PlayerModel(scrobblePreferences: nil, hapticsPreferences: nil, soundPreferences: nil)
      defer { player.stop() }
      player.volume = 0
      let songs = (0..<10_000).map { index in
        var song = seeds[index % seeds.count]
        song = Song(videoId: "stress-\(index)", title: "Title \(index)", artist: song.artist,
          durationText: song.durationText, localFile: song.localFile)
        return song
      }
      var largestGap = Duration.zero
      var last = ContinuousClock.now
      let heartbeat = Task { @MainActor in
        while !Task.isCancelled {
          try? await Task.sleep(for: .milliseconds(10))
          let now = ContinuousClock.now
          largestGap = max(largestGap, last.duration(to: now)); last = now
        }
      }
      defer { heartbeat.cancel() }
      var maximumTap = Duration.zero
      for iteration in 0..<180 {
        if iteration % 10 == 0 {
          player.pitch = iteration % 3 - 1
          player.speed = iteration % 20 == 0 ? 1 : 1.25
          player.effects = iteration % 20 == 0 ? ["reverb", "echo", "eightd"] : []
        }
        let selected = iteration * 117 % songs.count
        let started = ContinuousClock.now
        player.play(songs[selected], context: songs)
        maximumTap = max(maximumTap, started.duration(to: .now))
        try await Task.sleep(for: .milliseconds(iteration % 3 == 0 ? 15 : 90))
      }
      player.stop()
      try await Task.sleep(for: .milliseconds(50))
      print("SELECTION_STRESS taps=180 queue=10000 maximumTap=\(maximumTap) maximumMainActorGap=\(largestGap)")
      XCTAssertLessThan(maximumTap, .milliseconds(500))
      XCTAssertLessThan(largestGap, .milliseconds(500))
    }
  }

  func testPlaybackSessionDoesNotRequestOptionsRestrictedToRecordingCategories() async throws {
    try await withQueue { player, songs in
      player.playQueue(songs)
      try await Task.sleep(for: .milliseconds(200))
      let session = AVAudioSession.sharedInstance()
      XCTAssertEqual(session.category, .playback)
      XCTAssertEqual(session.mode, .default)
      XCTAssertFalse(session.categoryOptions.contains(.allowAirPlay),
        "allowAirPlay is only valid with playAndRecord; playback already supports AirPlay")
      XCTAssertFalse(session.categoryOptions.contains(.defaultToSpeaker))
      XCTAssertTrue(player.isPlaybackEngineActive)
      player.next()
      try await Task.sleep(for: .milliseconds(200))
      XCTAssertTrue(player.isPlaybackEngineActive)
    }
  }

  func testManualSkipButtonsWrapAtBothQueueEndsWithoutChangingRepeatMode() async throws {
    try await withQueue { player, songs in
      player.repeatMode = 0
      player.playQueue(songs, start: songs.count - 1)
      XCTAssertTrue(player.canSkipNext); XCTAssertTrue(player.canSkipPrevious)
      player.next()
      XCTAssertEqual(player.current?.id, songs.first?.id)
      player.previous()
      XCTAssertEqual(player.current?.id, songs.last?.id)
      XCTAssertEqual(player.repeatMode, 0)
      player.playQueue([songs[0]])
      XCTAssertTrue(player.canSkipNext); XCTAssertTrue(player.canSkipPrevious)
      player.next(); XCTAssertEqual(player.current?.id, songs[0].id)
      player.previous(); XCTAssertEqual(player.current?.id, songs[0].id)
    }
  }

  func testShortStartupAudioWaitsForTheFullFileInsteadOfReplayingItsBeginning() async throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let format = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: 48000, channels: 2))
    func write(_ name: String, seconds: Int) throws -> URL {
      let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(seconds * 48000)))
      buffer.frameLength = buffer.frameCapacity
      for frame in 0..<Int(buffer.frameLength) {
        let frequency = frame < 48000 ? 440.0 : 880.0
        let sample = Float(0.25 * sin(2 * .pi * frequency * Double(frame) / 48000))
        for channel in 0..<2 { buffer.floatChannelData![channel][frame] = sample }
      }
      let url = folder.appendingPathComponent(name + ".caf")
      try AVAudioFile(forWriting: url, settings: format.settings).write(from: buffer)
      return url
    }
    let prefix = try write("prefix", seconds: 1), complete = try write("complete", seconds: 4)
    let player = PlayerModel(scrobblePreferences: nil, hapticsPreferences: nil, soundPreferences: nil)
    defer { player.stop() }
    let output = try await player.captureNetworkHandoffForAudit(url: complete, startupURL: prefix, seconds: 3.3, handoffAfter: 2)
    let gap = Array(output.samples[Int(output.rate * 1.35)..<Int(output.rate * 1.65)])
    let audible = Array(output.samples[Int(output.rate * 2.7)..<Int(output.rate * 3.0)])
    let rms = sqrt(gap.reduce(0.0) { $0 + Double($1) * Double($1) } / Double(gap.count))
    let crossings = zip(audible, audible.dropFirst()).filter { $0.0 <= 0 && $0.1 > 0 }.count
    let frequency = Double(crossings) * output.rate / Double(audible.count)
    print("PREFIX_WAIT gap_rms=\(rms) resumed_frequency=\(frequency) position=\(player.position)")
    XCTAssertLessThan(rms, 0.003, "A slow full download must not repeat the startup audio")
    XCTAssertEqual(frequency, 880, accuracy: 20, "The handoff must continue after the prefix, not restart at 440Hz")
  }

  func testSoundSettingsRestoreTogetherWithoutOverwritingOtherSavedValues() {
    let suite = "sound-restore-" + UUID().uuidString
    let defaults = UserDefaults(suiteName: suite)!
    defer { defaults.removePersistentDomain(forName: suite) }
    defaults.set(Float(1.5), forKey: "sound_speed")
    defaults.set(-3, forKey: "sound_pitch")
    defaults.set(["reverb", "bass"], forKey: "sound_effects")
    let player = PlayerModel(scrobblePreferences: nil, hapticsPreferences: nil, soundPreferences: defaults)
    defer { player.stop() }
    XCTAssertEqual(player.speed, 1.5)
    XCTAssertEqual(player.pitch, -3)
    XCTAssertEqual(player.effects, ["reverb", "bass"])
    XCTAssertEqual(player.appliedPitchCents, -300, accuracy: 0.01)
    XCTAssertEqual(player.appliedPlaybackRate, 1.5, accuracy: 0.001)
    XCTAssertEqual(player.appliedAndroidEffects, ["reverb", "bass"])
    XCTAssertEqual(defaults.integer(forKey: "sound_pitch"), -3)
    XCTAssertEqual(Set(defaults.stringArray(forKey: "sound_effects") ?? []), ["reverb", "bass"])
    player.stop()
    let relaunched = PlayerModel(scrobblePreferences: nil, hapticsPreferences: nil,
      soundPreferences: UserDefaults(suiteName: suite))
    defer { relaunched.stop() }
    XCTAssertEqual(relaunched.speed, 1.5)
    XCTAssertEqual(relaunched.pitch, -3)
    XCTAssertEqual(relaunched.effects, ["reverb", "bass"])
    relaunched.resetSound()
    let reset = PlayerModel(scrobblePreferences: nil, hapticsPreferences: nil,
      soundPreferences: UserDefaults(suiteName: suite))
    defer { reset.stop() }
    XCTAssertEqual(reset.speed, 1)
    XCTAssertEqual(reset.pitch, 0)
    XCTAssertTrue(reset.effects.isEmpty)
  }

  func testRetryAfterAnAudioSessionFailureKeepsThePreparedRecordingAndPosition() async throws {
    try await withQueue { player, songs in
      player.playQueue([songs[0]])
      try await Task.sleep(for: .milliseconds(150))
      player.seek(3)
      try await Task.sleep(for: .milliseconds(100))
      let position = player.position
      let entry = player.current?.queueEntryID
      player.simulateAudioSessionFailureForAudit()
      XCTAssertFalse(player.isPlaying)
      player.retry()
      try await Task.sleep(for: .milliseconds(200))
      XCTAssertTrue(player.isPlaybackEngineActive)
      XCTAssertGreaterThanOrEqual(player.position, position - 0.05, "An activation failure must not turn a retry into a restart")
      XCTAssertLessThan(player.position, position + 0.5)
      XCTAssertEqual(player.current?.queueEntryID, entry)
    }
  }

  func testManualPlayAfterAnInterruptionWithoutAnEndNotificationKeepsThePositionAndCanChangeSongs() async throws {
    try await withQueue { player, songs in
      player.playQueue(songs)
      try await Task.sleep(for: .milliseconds(120))
      player.seek(3)
      try await Task.sleep(for: .milliseconds(100))
      let saved = player.position
      let entry = player.current?.queueEntryID
      NotificationCenter.default.post(name: AVAudioSession.interruptionNotification, object: AVAudioSession.sharedInstance(),
        userInfo: [AVAudioSessionInterruptionTypeKey: AVAudioSession.InterruptionType.began.rawValue])
      try await Task.sleep(for: .milliseconds(40))
      player.simulateEngineConfigurationChangeForAudit()
      try await Task.sleep(for: .milliseconds(40))
      player.toggle()
      try await Task.sleep(for: .milliseconds(200))
      XCTAssertTrue(player.isPlaybackEngineActive, "Explicit play must try to reactivate even without an interruption-ended notification")
      XCTAssertTrue(player.isPlaying)
      XCTAssertGreaterThanOrEqual(player.position, saved - 0.08)
      XCTAssertLessThan(player.position, saved + 0.5)
      XCTAssertEqual(player.current?.queueEntryID, entry)
      NotificationCenter.default.post(name: AVAudioSession.interruptionNotification, object: AVAudioSession.sharedInstance(),
        userInfo: [AVAudioSessionInterruptionTypeKey: AVAudioSession.InterruptionType.began.rawValue])
      try await Task.sleep(for: .milliseconds(40))
      player.play(songs[1], context: songs)
      try await Task.sleep(for: .milliseconds(200))
      XCTAssertTrue(player.isPlaybackEngineActive, "A new user selection must not inherit a stale interrupted flag")
      XCTAssertTrue(player.isPlaying)
      XCTAssertEqual(player.current?.id, songs[1].id)
    }
  }

  func testRepeatedInterruptionSignalsNeverReplaceTheSavedPositionWithAStoppedClock() async throws {
    try await withQueue { player, songs in
      player.playQueue([songs[0]])
      try await Task.sleep(for: .milliseconds(500))
      let before = player.position
      XCTAssertGreaterThan(before, 0.25)
      for _ in 0..<2 {
        NotificationCenter.default.post(name: AVAudioSession.interruptionNotification, object: AVAudioSession.sharedInstance(),
          userInfo: [AVAudioSessionInterruptionTypeKey: AVAudioSession.InterruptionType.began.rawValue])
        try await Task.sleep(for: .milliseconds(30))
        player.simulateEngineConfigurationChangeForAudit()
        try await Task.sleep(for: .milliseconds(30))
      }
      XCTAssertGreaterThanOrEqual(player.position, before - 0.05)
      NotificationCenter.default.post(name: AVAudioSession.interruptionNotification, object: AVAudioSession.sharedInstance(),
        userInfo: [AVAudioSessionInterruptionTypeKey: AVAudioSession.InterruptionType.ended.rawValue,
          AVAudioSessionInterruptionOptionKey: 0])
      try await Task.sleep(for: .milliseconds(30))
      player.toggle()
      try await Task.sleep(for: .milliseconds(200))
      XCTAssertTrue(player.isPlaybackEngineActive)
      XCTAssertGreaterThanOrEqual(player.position, before - 0.05)
    }
  }

  func testSystemArtworkIsPreparedAtItsDisplayResolutionWithoutLosingItsRecording() async throws {
    try await withQueue { player, songs in
      let format = UIGraphicsImageRendererFormat()
      format.scale = 1
      let data = UIGraphicsImageRenderer(size: CGSize(width: 1600, height: 1600), format: format)
        .pngData { context in UIColor.red.setFill(); context.fill(CGRect(x: 0, y: 0, width: 1600, height: 1600)) }
      let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".png")
      try data.write(to: url)
      defer { try? FileManager.default.removeItem(at: url) }
      var song = songs[0]
      song.thumbnailURL = url
      player.play(song, context: [song])
      let deadline = ContinuousClock.now.advanced(by: .seconds(3))
      var artwork: MPMediaItemArtwork?
      repeat {
        try await Task.sleep(for: .milliseconds(20))
        artwork = MPNowPlayingInfoCenter.default().nowPlayingInfo?[MPMediaItemPropertyArtwork] as? MPMediaItemArtwork
      } while artwork == nil && ContinuousClock.now < deadline
      let prepared = try XCTUnwrap(artwork)
      XCTAssertLessThanOrEqual(max(prepared.bounds.width, prepared.bounds.height), 544)
      let image = prepared.image(at: CGSize(width: 96, height: 96))
      let cgImage = try XCTUnwrap(image?.cgImage)
      XCTAssertLessThanOrEqual(max(cgImage.width, cgImage.height), 544)
      XCTAssertGreaterThan(min(cgImage.width, cgImage.height), 0)
      XCTAssertEqual(player.current?.id, song.id)
      XCTAssertEqual(player.current?.thumbnailURL, url)
      print("SYSTEM_ARTWORK original=1600 prepared=\(cgImage.width)x\(cgImage.height) bytes=\(cgImage.bytesPerRow * cgImage.height)")
    }
  }
  func testAnInterruptionResumesOnlyWhenTheSystemAllowsItAndKeepsTheRecording() async throws {
    try await withQueue { player, songs in
      player.playQueue([songs[0]])
      try await Task.sleep(for: .milliseconds(150))
      let entry = player.current?.queueEntryID
      for allowed in [false, true] {
        if !player.playWhenReady { player.resume() }
        try await Task.sleep(for: .milliseconds(100))
        NotificationCenter.default.post(name: AVAudioSession.interruptionNotification, object: AVAudioSession.sharedInstance(),
          userInfo: [AVAudioSessionInterruptionTypeKey: AVAudioSession.InterruptionType.began.rawValue])
        try await Task.sleep(for: .milliseconds(30))
        XCTAssertFalse(player.isPlaying)
        NotificationCenter.default.post(name: AVAudioSession.interruptionNotification, object: AVAudioSession.sharedInstance(),
          userInfo: [AVAudioSessionInterruptionTypeKey: AVAudioSession.InterruptionType.ended.rawValue,
            AVAudioSessionInterruptionOptionKey: allowed ? AVAudioSession.InterruptionOptions.shouldResume.rawValue : 0])
        try await Task.sleep(for: .milliseconds(150))
        XCTAssertEqual(player.isPlaying, allowed)
        XCTAssertEqual(player.playWhenReady, allowed)
        XCTAssertEqual(player.current?.queueEntryID, entry)
        if allowed { XCTAssertTrue(player.isPlaybackEngineActive) }
      }
    }
  }
  func testInterruptedPlaybackReflectsPauseAndNeverOverridesAPauseDuringInterruption() async throws {
    try await withQueue { player, songs in
      player.playQueue([songs[0]])
      try await Task.sleep(for: .milliseconds(150))
      XCTAssertTrue(player.isPlaying)
      NotificationCenter.default.post(name: AVAudioSession.interruptionNotification, object: AVAudioSession.sharedInstance(),
        userInfo: [AVAudioSessionInterruptionTypeKey: AVAudioSession.InterruptionType.began.rawValue])
      try await Task.sleep(for: .milliseconds(30))
      XCTAssertFalse(player.isPlaying); XCTAssertFalse(player.playWhenReady)
      player.pause()
      NotificationCenter.default.post(name: AVAudioSession.interruptionNotification, object: AVAudioSession.sharedInstance(),
        userInfo: [AVAudioSessionInterruptionTypeKey: AVAudioSession.InterruptionType.ended.rawValue,
          AVAudioSessionInterruptionOptionKey: AVAudioSession.InterruptionOptions.shouldResume.rawValue])
      try await Task.sleep(for: .milliseconds(100))
      XCTAssertFalse(player.isPlaying); XCTAssertFalse(player.playWhenReady)
      player.toggle()
      try await Task.sleep(for: .milliseconds(150))
      XCTAssertTrue(player.isPlaying); XCTAssertTrue(player.isPlaybackEngineActive)
      XCTAssertEqual(player.current?.id, songs[0].id)
    }
  }

  func testStoppedEngineRecoversTheSameQueueEntryAndAPausedEngineWaitsForOneTap() async throws {
    try await withQueue { player, songs in
      player.playQueue(songs)
      try await Task.sleep(for: .milliseconds(150))
      let entry = player.current?.queueEntryID
      player.simulateEngineConfigurationChangeForAudit()
      try await Task.sleep(for: .milliseconds(200))
      XCTAssertEqual(player.current?.queueEntryID, entry)
      XCTAssertEqual(player.index, 0)
      XCTAssertTrue(player.isPlaybackEngineActive)
      player.pause()
      player.simulateEngineConfigurationChangeForAudit()
      try await Task.sleep(for: .milliseconds(100))
      XCTAssertFalse(player.isPlaying); XCTAssertFalse(player.playWhenReady)
      player.toggle()
      try await Task.sleep(for: .milliseconds(200))
      XCTAssertTrue(player.isPlaybackEngineActive)
      XCTAssertEqual(player.current?.queueEntryID, entry)
    }
  }

  func testPlayingAfterTheQueueEndsRestartsAudioInsteadOfOnlyChangingItsIcon() async throws {
    try await withQueue { player, songs in
      player.playQueue([songs[0]])
      try await Task.sleep(for: .milliseconds(100))
      player.seek(7.85)
      try await Task.sleep(for: .milliseconds(400))
      XCTAssertFalse(player.isPlaying)
      XCTAssertFalse(player.playWhenReady)
      player.toggle()
      try await Task.sleep(for: .milliseconds(150))
      XCTAssertTrue(player.isPlaybackEngineActive)
      XCTAssertLessThan(player.position, 1)
    }
  }

  func testRepeatedResumeDuringLoadingDoesNotRestartTheRequestAndToggleCanPauseIt() async throws {
    let probe = PreferredSongProbe()
    let player = PlayerModel(scrobblePreferences: nil, preferredSong: { song in try await probe.resolve(song) })
    defer { player.stop() }
    let song = Song(videoId: "pending", title: "Pending", artist: "Artist")
    player.play(song, context: [song])
    try await Task.sleep(for: .milliseconds(30))
    for _ in 0..<4 { player.resume() }
    player.toggle()
    XCTAssertFalse(player.playWhenReady)
    player.toggle()
    XCTAssertTrue(player.playWhenReady)
    try await Task.sleep(for: .milliseconds(30))
    let requests = await probe.requests
    XCTAssertEqual(requests, 1)
    player.stop()
    try await Task.sleep(for: .milliseconds(30))
    XCTAssertFalse(player.isPlaying); XCTAssertFalse(player.playWhenReady)
  }

  func testRejectedAudioEditionNeverStartsTheOriginalClipThroughTheStreamFallback() async throws {
    let player = PlayerModel(scrobblePreferences: nil, preferredSong: { _ in
      throw NetworkError.unplayable("No matching audio edition")
    })
    defer { player.stop() }
    let song = Song(videoId: "clip-must-not-stream", title: "Clip", artist: "Artist", musicVideoType: "MUSIC_VIDEO_TYPE_OMV")
    player.play(song, context: [song])
    try await Task.sleep(for: .milliseconds(100))
    guard case .failed(let message) = player.loadState else { return XCTFail("An audio-edition rejection must not launch a stream fallback") }
    XCTAssertTrue(message.contains("No matching audio edition"))
    XCTAssertFalse(player.isPlaying); XCTAssertFalse(player.playWhenReady)
  }
  func testSelectingAnotherTrackDoesNotReplayThePreviousEffectsDuringItsLoadingGap() async throws {
    let directory = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    let rate = 44100.0
    let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 2)!
    var songs: [Song] = []
    var files: [URL] = []
    defer { for file in files { try? FileManager.default.removeItem(at: file) } }
    for (index, frequency) in [440.0, 880.0].enumerated() {
      let url = directory.appendingPathComponent("selection-audio-\(UUID().uuidString).caf")
      files.append(url)
      let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 44100 * 3)!
      buffer.frameLength = buffer.frameCapacity
      for channel in 0..<2 {
        for frame in 0..<Int(buffer.frameLength) {
          buffer.floatChannelData![channel][frame] = Float(0.25 * sin(2 * .pi * frequency * Double(frame) / rate))
        }
      }
      let file = try AVAudioFile(forWriting: url, settings: format.settings)
      try file.write(from: buffer)
      songs.append(Song(videoId: "selection-\(index)", title: "Track \(index)", artist: "Artist", durationText: "0:03", localFile: url.lastPathComponent))
    }
    let delayedAudio = files[1]
    let player = PlayerModel(scrobblePreferences: nil,
      addonStream: { _ in
        ResolvedStream(url: delayedAudio, headers: [:], bitrate: 128000,
          mime: "audio/x-caf", contentLength: nil)
      }, addonDownload: { _ in
        try await Task.sleep(for: .milliseconds(1400))
        let temporary = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".caf")
        try FileManager.default.copyItem(at: delayedAudio, to: temporary)
        return temporary
      }, preferredSong: { $0 })
    player.resetSound()
    defer { player.stop(); player.resetSound() }
    let settings: [(pitch: Int, speed: Float, effects: Set<String>, skip: Bool)] = [
      (0, 1, [], false), (1, 1, [], true),
      (-2, 0.85, ["echo", "reverb"], false), (1, 1, ["echo", "reverb", "nightcore"], true),
    ]
    for setting in settings {
      songs[1] = Song(videoId: SourceTrackKey(sourceID: "selection-gap-audit", trackID: UUID().uuidString).rawValue,
        title: "Remote track", artist: "Artist", durationText: "0:03")
      let effects = setting.effects
      player.effects = effects
      player.pitch = setting.pitch
      player.speed = setting.speed
      let output = try await player.captureTrackSelectionForAudit(first: songs[0], second: songs[1], skip: setting.skip)
      func rms(_ start: Int, _ end: Int) -> Double {
        guard start >= 0, end <= output.samples.count, end > start else { return 0 }
        let power = output.samples[start..<end].reduce(0.0) { $0 + Double($1) * Double($1) }
        return sqrt(power / Double(end - start))
      }
      let audible = rms(output.selectionFrame - Int(output.rate * 0.15), output.selectionFrame)
      let gap = rms(output.selectionFrame + Int(output.rate * 0.08), output.selectionFrame + Int(output.rate * 0.23))
      let next = rms(output.samples.count - Int(output.rate * 0.15), output.samples.count)
      print("TRACK_SWITCH pitch=\(setting.pitch) speed=\(setting.speed) skip=\(setting.skip) effects=\(effects.sorted()) old_rms=\(audible) gap_rms=\(gap) new_rms=\(next) rate=\(output.rate)")
      XCTAssertGreaterThanOrEqual(output.samples.count, output.selectionFrame + Int(output.rate * 0.6))
      XCTAssertGreaterThan(audible, 0.03)
      XCTAssertLessThan(gap, 0.003, "The previous track must not continue through the next track's loading gap")
      XCTAssertGreaterThan(next, 0.03)
      XCTAssertEqual(player.current?.id, songs[1].id)
      XCTAssertEqual(player.appliedPitchCents, Float(setting.pitch + (effects.contains("nightcore") ? 4 : 0)) * 100, accuracy: 0.1)
      XCTAssertEqual(player.appliedPlaybackRate, setting.speed * (effects.contains("nightcore") ? 1.25 : 1), accuracy: 0.001)
      XCTAssertEqual(player.appliedAndroidEffects, effects)
    }
  }
  func testStreamingQueueAdvancesWhenTheOutputPausesAtItsNaturalEnd() async throws {
    let url = try XCTUnwrap(Bundle(for: Self.self).url(
      forResource: "tagged", withExtension: "m4a", subdirectory: "Fixtures/LocalAudio"))
    let player = PlayerModel(scrobblePreferences: nil, addonStream: { _ in
      ResolvedStream(url: url, headers: [:], bitrate: 128000, mime: "application/vnd.apple.mpegurl", contentLength: nil)
    }, preferredSong: { $0 })
    player.resetSound()
    player.autoplay = false
    defer { player.stop(); player.resetSound() }
    let songs = (0..<2).map {
      Song(videoId: SourceTrackKey(sourceID: "stream-end-audit", trackID: UUID().uuidString).rawValue,
        title: "Stream \($0)", artist: "Artist", durationText: "0:01")
    }
    player.playQueue(songs)
    let deadline = ContinuousClock.now.advanced(by: .seconds(8))
    while player.index == 0 && ContinuousClock.now < deadline {
      try await Task.sleep(for: .milliseconds(50))
    }
    XCTAssertEqual(player.index, 1, "KVO can report paused before the end notification; the remaining queue must still advance")
    XCTAssertEqual(player.current?.id, songs[1].id)
    while player.playWhenReady && ContinuousClock.now < deadline {
      try await Task.sleep(for: .milliseconds(50))
    }
    XCTAssertFalse(player.playWhenReady)
    XCTAssertFalse(player.isPlaying)
    player.toggle()
    try await Task.sleep(for: .milliseconds(150))
    XCTAssertTrue(player.isPlaybackEngineActive, "One tap must restart the ended stream")
    XCTAssertLessThan(player.position, 0.5)
  }
  func testPitchOneNetworkHandoffDoesNotInsertSilenceIntoTheRenderedAudio() async throws {
    let player = PlayerModel(scrobblePreferences: nil)
    player.resetSound()
    player.pitch = 1
    defer { player.stop(); player.resetSound() }
    let rate = 44100.0
    let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 2)!
    var files: [URL] = []
    defer { for url in files { try? FileManager.default.removeItem(at: url) } }
    for duration in [4.0, 1.6] {
      let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".caf")
      files.append(url)
      let buffer = AVAudioPCMBuffer(
        pcmFormat: format, frameCapacity: AVAudioFrameCount(rate * duration))!
      buffer.frameLength = buffer.frameCapacity
      for channel in 0..<2 {
        for frame in 0..<Int(buffer.frameLength) {
          buffer.floatChannelData![channel][frame] = Float(0.25 * sin(2 * .pi * 440 * Double(frame) / rate))
        }
      }
      let file = try AVAudioFile(forWriting: url, settings: format.settings)
      try file.write(from: buffer)
    }
    let samples = try player.renderAudioForAudit(
      url: files[0], outputRate: rate, seconds: 2.6, startupURL: files[1], handoffAfter: 1)
    XCTAssertEqual(samples.count, Int(rate * 2.6))
    var minimumRMS = Double.greatestFiniteMagnitude
    for start in stride(from: Int(rate * 0.6), to: Int(rate * 2.5), by: 512) {
      let power = samples[start..<min(start + 512, samples.count)].reduce(0.0) {
        $0 + Double($1) * Double($1)
      } / 512
      minimumRMS = min(minimumRMS, sqrt(power))
    }
    print("PITCH_ONE_HANDOFF minimum_512_sample_rms=\(minimumRMS)")
    XCTAssertGreaterThan(minimumRMS, 0.03, "A continuous tone must not fall silent at the file handoff")
    XCTAssertEqual(player.appliedPitchCents, 100, accuracy: 0.1)
    let realtime = try await player.captureNetworkHandoffForAudit(
      url: files[0], startupURL: files[1], seconds: 2.6)
    XCTAssertGreaterThan(realtime.samples.count, Int(realtime.rate * 2))
    var realtimeMinimum = Double.greatestFiniteMagnitude
    for start in stride(from: Int(realtime.rate * 0.6),
      to: min(Int(realtime.rate * 2.5), realtime.samples.count - 512), by: 512) {
      let power = realtime.samples[start..<start + 512].reduce(0.0) {
        $0 + Double($1) * Double($1)
      } / 512
      realtimeMinimum = min(realtimeMinimum, sqrt(power))
    }
    print("PITCH_ONE_REALTIME_HANDOFF minimum_512_sample_rms=\(realtimeMinimum) rate=\(realtime.rate)")
    XCTAssertGreaterThan(realtimeMinimum, 0.03, "The live engine handoff must not insert a silent buffer")
  }

  func testNeutralPlaybackPreservesMeasuredPitchAcrossAudioFormats() throws {
    let player = PlayerModel(scrobblePreferences: nil)
    player.resetSound()
    defer {
      player.stop()
      player.resetSound()
    }
    for inputRate in [44100.0, 48000.0] {
      for channels: AVAudioChannelCount in [1, 2] {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(
          UUID().uuidString + ".caf")
        defer { try? FileManager.default.removeItem(at: url) }
        let format = AVAudioFormat(standardFormatWithSampleRate: inputRate, channels: channels)!
        let buffer = AVAudioPCMBuffer(
          pcmFormat: format, frameCapacity: AVAudioFrameCount(inputRate * 4))!
        buffer.frameLength = buffer.frameCapacity
        for channel in 0..<Int(channels) {
          for frame in 0..<Int(buffer.frameLength) {
            buffer.floatChannelData![channel][frame] = Float(
              0.25 * sin(2 * .pi * 440 * Double(frame) / inputRate))
          }
        }
        do {
          let file = try AVAudioFile(forWriting: url, settings: format.settings)
          try file.write(from: buffer)
        }
        for outputRate in [44100.0, 48000.0] {
          let samples = try player.renderAudioForAudit(url: url, outputRate: outputRate, seconds: 2)
          XCTAssertEqual(samples.count, Int(outputRate * 2))
          let measured = Self.frequency(samples, sampleRate: outputRate)
          let cents = 1200 * log2(measured / 440)
          print(
            "NEUTRAL_AUDIO input=\(inputRate) channels=\(channels) output=\(outputRate) Hz=\(measured) cents=\(cents) setting=\(player.pitch)"
          )
          XCTAssertEqual(player.pitch, 0)
          XCTAssertLessThan(abs(cents), 5, "The output must preserve the source pitch")
        }
      }
    }
  }

  private static func frequency(_ samples: [Float], sampleRate: Double) -> Double {
    let start = Int(sampleRate * 0.5)
    var crossings: [Double] = []
    for i in max(1, start)..<samples.count where samples[i - 1] <= 0 && samples[i] > 0 {
      let fraction = Double(-samples[i - 1] / (samples[i] - samples[i - 1]))
      crossings.append(Double(i - 1) + fraction)
    }
    guard crossings.count > 2, let first = crossings.first, let last = crossings.last else {
      return 0
    }
    return Double(crossings.count - 1) * sampleRate / (last - first)
  }

  func testSystemMetadataExistsBeforeHomeGestureAndSurvivesForegroundBackgroundChanges() {
    let player = PlayerModel(scrobblePreferences: nil)
    defer { player.stop() }
    player.queue = [Song(videoId: "metadata-clock", title: "A title", artist: "An artist", isExplicit: true)]
    player.index = 0
    player.duration = 180
    player.position = 42
    let center = MPNowPlayingInfoCenter.default()
    player.setAppInBackground(false)
    XCTAssertEqual(center.nowPlayingInfo?[MPMediaItemPropertyTitle] as? String, "A title")
    player.setAppInBackground(true)
    XCTAssertEqual(center.nowPlayingInfo?[MPMediaItemPropertyTitle] as? String, "A title")
    XCTAssertEqual(center.nowPlayingInfo?[MPMediaItemPropertyIsExplicit] as? Bool, true)
    XCTAssertEqual(
      center.nowPlayingInfo?[MPNowPlayingInfoPropertyElapsedPlaybackTime] as? Double, 42)
    player.setAppInBackground(false)
    XCTAssertEqual(center.nowPlayingInfo?[MPMediaItemPropertyTitle] as? String, "A title")
    player.pause()
    XCTAssertEqual((center.nowPlayingInfo?[MPNowPlayingInfoPropertyPlaybackRate] as? NSNumber)?.doubleValue, 0)
    player.position = 90
    player.queue[0].isExplicit = false
    player.setAppInBackground(true)
    XCTAssertEqual(center.nowPlayingInfo?[MPMediaItemPropertyIsExplicit] as? Bool, false)
    XCTAssertEqual(
      center.nowPlayingInfo?[MPNowPlayingInfoPropertyElapsedPlaybackTime] as? Double, 90)
    player.setAppInBackground(false)
    XCTAssertEqual(center.nowPlayingInfo?[MPMediaItemPropertyTitle] as? String, "A title")
    player.stop()
    XCTAssertEqual((center.nowPlayingInfo?[MPNowPlayingInfoPropertyPlaybackRate] as? NSNumber)?.doubleValue, 0)
    player.queue = []
    player.index = -1
    player.setAppInBackground(false)
    XCTAssertNil(center.nowPlayingInfo)
  }

  func testNowPlayingRepublishesTheCurrentRecordingIfTheSystemClearsItsMetadata() async throws {
    try await withQueue { player, songs in
      let center = MPNowPlayingInfoCenter.default()
      player.playQueue(songs)
      let started = ContinuousClock.now.advanced(by: .seconds(3))
      while player.position <= 0.1, ContinuousClock.now < started {
        try await Task.sleep(for: .milliseconds(50))
      }
      XCTAssertGreaterThan(player.position, 0.1)
      let elapsed = try XCTUnwrap(center.nowPlayingInfo?[MPNowPlayingInfoPropertyElapsedPlaybackTime] as? Double)
      let initialPosition = player.position
      try await Task.sleep(for: .milliseconds(1200))
      XCTAssertGreaterThan(player.position, initialPosition + 0.5)
      XCTAssertEqual(center.nowPlayingInfo?[MPNowPlayingInfoPropertyElapsedPlaybackTime] as? Double, elapsed)
      center.nowPlayingInfo = nil
      let republished = ContinuousClock.now.advanced(by: .seconds(2))
      while center.nowPlayingInfo == nil, ContinuousClock.now < republished {
        try await Task.sleep(for: .milliseconds(50))
      }
      XCTAssertEqual(center.nowPlayingInfo?[MPNowPlayingInfoPropertyExternalContentIdentifier] as? String,
        songs[0].videoId)
      XCTAssertEqual(center.nowPlayingInfo?[MPMediaItemPropertyTitle] as? String, songs[0].title)
    }
  }

  private func withQueue(_ run: (PlayerModel, [Song]) async throws -> Void) async throws {
    let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    let url = documents.appendingPathComponent("queue-identity-" + UUID().uuidString + ".caf")
    let format = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 2)!
    let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 44100 * 8)!
    buffer.frameLength = buffer.frameCapacity
    let file = try AVAudioFile(forWriting: url, settings: format.settings)
    try file.write(from: buffer)
    let songs = (0..<4).map { index in
      Song(
        videoId: "recording-\(index)", title: index < 2 ? "Same title" : "Track \(index)",
        artist: "Artist \(index)", durationText: "0:08", localFile: url.lastPathComponent)
    }
    let player = PlayerModel(scrobblePreferences: nil)
    defer {
      player.stop()
      player.resetSound()
      try? FileManager.default.removeItem(at: url)
    }
    player.resetSound()
    player.autoplay = false
    try await run(player, songs)
  }

  func testQueueJumpSelectsTheExactDuplicateEntry() async throws {
    try await withQueue { player, songs in
      player.playQueue([songs[0], songs[1], songs[1], songs[2]])
      let duplicateEntry = player.queue[2].queueEntryID
      XCTAssertNotEqual(player.queue[1].queueEntryID, duplicateEntry)
      player.jumpToQueueEntry(2)
      try await Task.sleep(for: .milliseconds(100))
      XCTAssertEqual(player.current?.queueEntryID, duplicateEntry)
      XCTAssertEqual(player.index, 1)
      XCTAssertEqual(player.queue.map(\.id), [songs[0].id, songs[1].id, songs[2].id])
    }
  }

  func testManualTracksAreConsumedOnceAndRepeatKeepsTheContext() async throws {
    try await withQueue { player, songs in
      player.playQueue([songs[0], songs[3]])
      player.addToQueue([songs[1], songs[2]])
      let contextEntry = player.queue.last?.queueEntryID
      player.next()
      XCTAssertEqual(player.current?.id, songs[1].id)
      player.next()
      XCTAssertEqual(player.current?.id, songs[2].id)
      XCTAssertEqual(player.queue.count, 4)
      player.next()
      XCTAssertEqual(player.current?.queueEntryID, contextEntry)
      XCTAssertEqual(player.queue.map(\.id), [songs[0].id, songs[3].id])
      XCTAssertEqual(player.index, 1)
      player.repeatMode = 2
      player.next()
      XCTAssertEqual(player.current?.id, songs[0].id)
      player.next()
      XCTAssertEqual(player.current?.id, songs[3].id)
    }
  }

  func testRemovingHistoryDoesNotLoseTheCurrentAudioCompletion() async throws {
    try await withQueue { player, songs in
      player.playQueue(songs)
      player.jumpToQueueEntry(2)
      try await Task.sleep(for: .milliseconds(120))
      let currentEntry = player.current?.queueEntryID
      player.seek(7.85)
      player.removeQueueEntry(0)
      XCTAssertEqual(player.current?.queueEntryID, currentEntry)
      XCTAssertEqual(player.index, 0)
      try await Task.sleep(for: .milliseconds(450))
      XCTAssertEqual(player.current?.id, songs[3].id)
    }
  }

  func testRepeatedSeeksAndAudioChangesKeepEverySelectedRecording() async throws {
    try await withQueue { player, songs in
      for song in songs {
        player.play(song, context: songs)
        try await Task.sleep(for: .milliseconds(100))
        for target in [1.0, 4.0, 0.0, 6.0, 2.0] {
          player.seek(target)
          player.toggleEffect("echo")
          player.pitch = Int(target)
          player.speed = target > 3 ? 1.25 : 1
          try await Task.sleep(for: .milliseconds(50))
          XCTAssertEqual(player.current?.id, song.id)
          XCTAssertEqual(player.index, songs.firstIndex(of: song))
        }
      }
    }
  }

  func testRapidSelectionsIgnoreCompletionsFromPreviousPlayback() async throws {
    try await withQueue { player, songs in
      player.play(songs[0], context: songs)
      try await Task.sleep(for: .milliseconds(100))
      for selection in [3, 1, 0, 2, 1] {
        player.play(songs[selection], context: songs)
        await Task.yield()
      }
      try await Task.sleep(for: .milliseconds(250))
      XCTAssertEqual(player.current?.id, songs[1].id)
      XCTAssertEqual(player.index, 1)
      player.pause()
      player.seek(3)
      player.resume()
      try await Task.sleep(for: .milliseconds(150))
      XCTAssertEqual(player.current?.id, songs[1].id)
    }
  }

  func testDuplicateQueueEntriesAndPreviousNeverSkipUnexpectedly() async throws {
    try await withQueue { player, songs in
      let queue = [songs[0], songs[0], songs[1], songs[2]]
      player.playQueue(queue, start: 1)
      try await Task.sleep(for: .milliseconds(100))
      player.seek(2)
      try await Task.sleep(for: .milliseconds(100))
      XCTAssertEqual(player.index, 1)
      player.next()
      try await Task.sleep(for: .milliseconds(100))
      XCTAssertEqual(player.current?.id, songs[1].id)
      XCTAssertEqual(player.index, 2)
      player.previous()
      try await Task.sleep(for: .milliseconds(100))
      XCTAssertEqual(player.index, 1)
      XCTAssertEqual(player.current?.id, songs[0].id)
    }
  }

  func testSelectionUsesIdentityWhenMetadataChangedOrContextOmitsSong() async throws {
    try await withQueue { player, songs in
      var refreshed = songs[2]
      refreshed.albumName = "Resolved album"
      player.play(refreshed, context: songs)
      XCTAssertEqual(player.index, 2)
      XCTAssertEqual(player.current?.albumName, "Resolved album")
      player.play(songs[3], context: [songs[0], songs[1]])
      XCTAssertEqual(player.current?.id, songs[3].id)
      XCTAssertEqual(player.queue.map(\.id), [songs[3].id, songs[0].id, songs[1].id])
    }
  }

  func testRealEndStillAdvancesExactlyOnceAfterRepeatedSeeks() async throws {
    try await withQueue { player, songs in
      player.play(songs[0], context: songs)
      try await Task.sleep(for: .milliseconds(100))
      player.seek(3)
      player.seek(6)
      player.seek(7.7)
      let deadline = ContinuousClock.now.advanced(by: .seconds(3))
      while player.index == 0 && ContinuousClock.now < deadline {
        try await Task.sleep(for: .milliseconds(50))
      }
      XCTAssertEqual(player.index, 1)
      try await Task.sleep(for: .milliseconds(150))
      XCTAssertEqual(player.index, 1)
      XCTAssertEqual(player.current?.id, songs[1].id)
    }
  }
}

final class PlaybackPresentationClockTests: XCTestCase {
  func testFrameCadenceDoesNotChangeTimeOrDoubleCountAnAudioSample() {
    let start = Date(timeIntervalSince1970: 1000)
    for hz in [60, 120] {
      for frame in 0..<hz {
        let elapsed = Double(frame) / Double(hz)
        let sample = floor(elapsed / 0.2) * 0.2
        let value = PlaybackPresentationClock.position(
          sampledPosition: 72 + sample, sampledAt: start.addingTimeInterval(sample),
          frameAt: start.addingTimeInterval(elapsed), running: true, rate: 1, duration: 200)
        XCTAssertEqual(value, 72 + elapsed, accuracy: 0.000001)
      }
    }
  }
  func testPauseSeekBufferingAndRateUseTheAudioAnchor() {
    let now = Date(timeIntervalSince1970: 1000)
    func position(_ base: Double, elapsed: Double, running: Bool = true, rate: Double = 1) -> Double
    {
      PlaybackPresentationClock.position(
        sampledPosition: base, sampledAt: now,
        frameAt: now.addingTimeInterval(elapsed), running: running, rate: rate, duration: 200)
    }
    XCTAssertEqual(position(83, elapsed: 60, running: false), 83)
    XCTAssertEqual(position(12, elapsed: 0), 12)
    XCTAssertEqual(position(12, elapsed: 0.1, rate: 1.5), 12.15, accuracy: 0.000001)
    XCTAssertEqual(position(12, elapsed: -0.01), 12)
    XCTAssertEqual(position(12, elapsed: 10), 12.25)
    XCTAssertEqual(position(199.9, elapsed: 0.25), 200)
  }
}

private actor PreferredSongProbe {
  var requests = 0
  func resolve(_ song: Song) async throws -> Song {
    requests += 1
    try await Task.sleep(for: .seconds(5))
    return song
  }
}

private actor OfflineEditionProbe {
  private(set) var requests = 0
  func resolve(_ song: Song) throws -> Song {
    requests += 1
    throw URLError(.notConnectedToInternet)
  }
}

private actor GaplessPreparationProbe {
  private(set) var count = 0
  func record() { count += 1 }
}
