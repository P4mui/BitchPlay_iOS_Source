import AVFoundation
import BitchPlayAudioCore
import MediaPlayer
import XCTest

@testable import BitchPlay

final class NetworkPlaybackTests: XCTestCase {
  @MainActor
  func testColdLaunchRestoresTheLastTrackAndResumesFromItsSavedPosition() async throws {
    let suite = "player-checkpoint-" + UUID().uuidString
    let prefs = try XCTUnwrap(UserDefaults(suiteName: suite))
    let fixture = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "tagged",
      withExtension: "m4a", subdirectory: "Fixtures/LocalAudio"))
    let filename = "resume-" + UUID().uuidString + ".m4a"
    let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    let file = documents.appendingPathComponent(filename)
    try FileManager.default.copyItem(at: fixture, to: file)
    defer {
      prefs.removePersistentDomain(forName: suite)
      try? FileManager.default.removeItem(at: file)
    }
    let track = Song(videoId: "local:" + filename, title: "Resume Test", artist: "Test", localFile: filename)
    let before = PlayerModel(scrobblePreferences: nil, hapticsPreferences: nil,
      soundPreferences: nil, playbackPreferences: prefs)
    before.volume = 0
    before.autoplay = false
    before.play(track, context: [track], source: "Test Album")
    for _ in 0..<100 where before.loadState != .ready { try await Task.sleep(for: .milliseconds(10)) }
    XCTAssertEqual(before.loadState, .ready)
    let readyCheckpoint = try XCTUnwrap(prefs.data(forKey: "player_playback_checkpoint"))
    let readyFields = try XCTUnwrap(JSONSerialization.jsonObject(with: readyCheckpoint) as? [String: Any])
    XCTAssertEqual(try XCTUnwrap(readyFields["duration"] as? Double), 1.25, accuracy: 0.02)
    before.pause()
    before.seek(0.65)
    before.setAppInBackground(true)
    before.stop()

    let restored = PlayerModel(scrobblePreferences: nil, hapticsPreferences: nil,
      soundPreferences: nil, playbackPreferences: prefs)
    restored.volume = 0
    restored.autoplay = false
    defer { restored.stop() }
    XCTAssertEqual(restored.current?.id, track.id)
    XCTAssertEqual(restored.playbackSource, "Test Album")
    XCTAssertEqual(restored.position, 0.65, accuracy: 0.02)
    XCTAssertEqual(restored.duration, 1.25, accuracy: 0.02)
    XCTAssertFalse(restored.playWhenReady)
    XCTAssertFalse(restored.isPlaybackEngineActive)

    restored.resume()
    for _ in 0..<100 where restored.loadState != .ready { try await Task.sleep(for: .milliseconds(10)) }
    XCTAssertEqual(restored.loadState, .ready, restored.playbackDiagnostics)
    XCTAssertGreaterThanOrEqual(restored.position, 0.63)
    XCTAssertTrue(restored.isPlaybackEngineActive)
  }

  @MainActor
  func testDownloadedAudioMetadataKeepsCompressedAudioAndEmbedsCover() async throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let source = folder.appendingPathComponent("source.m4a")
    do {
      let file = try AVAudioFile(forWriting: source, settings: [AVFormatIDKey: kAudioFormatMPEG4AAC,
        AVSampleRateKey: 44100, AVNumberOfChannelsKey: 1, AVEncoderBitRateKey: 128000])
      let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 44100))
      buffer.frameLength = 44100
      let samples = try XCTUnwrap(buffer.floatChannelData?[0])
      for i in 0..<44100 { samples[i] = Float(sin(Double(i) * 2 * .pi * 440 / 44100)) * 0.1 }
      try file.write(from: buffer)
    }
    let cover = folder.appendingPathComponent("cover.png")
    let image = UIGraphicsImageRenderer(size: CGSize(width: 32, height: 32)).image { context in
      UIColor.blue.setFill()
      context.fill(CGRect(x: 0, y: 0, width: 32, height: 32))
    }
    try XCTUnwrap(image.pngData()).write(to: cover)
    let song = Song(videoId: "metadata-test", title: "Étoiles / Live", artist: "Artiste: Test",
      thumbnailURL: cover, albumName: "Album de test")
    let tagged = try await DownloadAudioMetadata.prepare(source, song: song)
    defer { try? FileManager.default.removeItem(at: tagged) }
    let asset = AVURLAsset(url: tagged)
    let metadata = try await asset.load(.commonMetadata)
    print("DOWNLOAD_METADATA identifiers=\(metadata.map { $0.identifier?.rawValue ?? "nil" }) keys=\(metadata.map { $0.commonKey?.rawValue ?? "nil" })")
    for (key, expected) in [(AVMetadataKey.commonKeyTitle, song.title),
      (.commonKeyArtist, song.artist), (.commonKeyAlbumName, song.albumName!)] {
      let item = try XCTUnwrap(metadata.first { $0.commonKey == key })
      let value = try await item.load(.stringValue)
      XCTAssertEqual(value, expected)
    }
    let artwork = try XCTUnwrap(metadata.first { $0.commonKey == .commonKeyArtwork })
    let bytes = try await artwork.load(.dataValue)
    XCTAssertNotNil(bytes.flatMap(UIImage.init(data:)))
    let original = try await compressedAudioPackets(source)
    let exported = try await compressedAudioPackets(tagged)
    XCTAssertFalse(original.isEmpty)
    XCTAssertEqual(original, exported)
    let name = DownloadAudioMetadata.fileName(song: song, extension: "m4a", directory: folder)
    XCTAssertEqual(name, "Artiste Test - Étoiles Live.m4a")
    try Data().write(to: folder.appendingPathComponent(name))
    XCTAssertEqual(DownloadAudioMetadata.fileName(song: song, extension: "m4a", directory: folder),
      "Artiste Test - Étoiles Live (2).m4a")
  }

  @MainActor private func compressedAudioPackets(_ url: URL) async throws -> Data {
    let asset = AVURLAsset(url: url)
    let tracks = try await asset.loadTracks(withMediaType: .audio)
    let track = try XCTUnwrap(tracks.first)
    let reader = try AVAssetReader(asset: asset)
    let output = AVAssetReaderTrackOutput(track: track, outputSettings: nil)
    reader.add(output)
    XCTAssertTrue(reader.startReading())
    var bytes = Data()
    while let sample = output.copyNextSampleBuffer(), let block = CMSampleBufferGetDataBuffer(sample) {
      let length = CMBlockBufferGetDataLength(block)
      var chunk = Data(count: length)
      let status = chunk.withUnsafeMutableBytes {
        CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: length, destination: $0.baseAddress!)
      }
      XCTAssertEqual(status, kCMBlockBufferNoErr)
      bytes.append(chunk)
    }
    if let error = reader.error { throw error }
    return bytes
  }

  @MainActor
  func testReportedVictoriousClientByteRanges() async throws {
    let resolver = AndroidAudioResolver()
    WebPoTokenHost.install(on: resolver)
    let visitor = try await InnertubeClient().ensureVisitorData()
    for (id, quality) in [("9innWzzeAHo", Int32(64)), ("jHVuE_BmsVA", Int32(64)),
      ("9innWzzeAHo", Int32.max), ("jHVuE_BmsVA", Int32.max)] {
      var excluded: Set<String> = []
      for _ in 0..<2 {
        let stream: ResolvedStream? = await withCheckedContinuation { continuation in
          _ = resolver.resolveForLocale(videoId: id, cookie: nil,
            visitorData: visitor, language: "en",
            region: "US", maxKbps: quality, requireM4a: false, uploaded: false,
            excludedClients: excluded) { audio, reason in
              if let reason { print("VICTORIOUS_PROBE id=\(id) resolver=\(reason)") }
              let stream = audio.flatMap { result -> ResolvedStream? in
                guard let url = URL(string: result.url) else { return nil }
                return ResolvedStream(url: url, headers: result.headers, bitrate: Int(result.bitrate),
                  mime: result.mimeType, contentLength: result.contentLength,
                  profileID: result.profileId, formatID: Int(result.itag), rangeChunkSize: result.rangeChunkSizeBytes)
              }
              continuation.resume(returning: stream)
            }
        }
        guard let stream, let profile = stream.profileID,
          let length = stream.contentLength, length > 0 else { break }
        excluded.insert(profile)
        let later = InnertubeClient.probeRange(contentLength: stream.contentLength, chunkSize: stream.rangeChunkSize)
        let session = URLSession(configuration: .ephemeral)
        for range in [Int64(0)...min(later.upperBound - later.lowerBound, length - 1), later] {
          let (data, response) = try await session.data(for: stream.rangeRequest(range, timeout: 8))
          let http = try XCTUnwrap(response as? HTTPURLResponse)
          print("VICTORIOUS_PROBE id=\(id) profile=\(profile) itag=\(stream.formatID ?? 0) range=\(range) http=\(http.statusCode) bytes=\(data.count)")
        }
      }
    }
  }

  @MainActor
  func testReportedAudioDownloadFailuresPlayAndDownloadTheExactRecording() async throws {
    UserDefaults.standard.set(true, forKey: "audio_backend_diagnostics")
    defer { UserDefaults.standard.removeObject(forKey: "audio_backend_diagnostics") }
    let songs = [
      Song(videoId: "2h8M185Yoeo", title: "I Can't Fucking Sing", artist: "The Weeknd",
        durationText: "0:13", musicVideoType: "MUSIC_VIDEO_TYPE_ATV"),
      Song(videoId: "OJmX73wTqzo", title: "Vagina", artist: "cupcakKe",
        durationText: "3:27", musicVideoType: "MUSIC_VIDEO_TYPE_ATV"),
      Song(videoId: "9innWzzeAHo", title: "Leave It All to Shine (feat. Victoria Justice & Miranda Cosgrove)",
        artist: "Victorious Cast & iCarly Cast", durationText: "2:12", musicVideoType: "MUSIC_VIDEO_TYPE_ATV"),
      Song(videoId: "jHVuE_BmsVA", title: "Make It Shine (Victorious Theme)",
        artist: "Victorious Cast & Victoria Justice", durationText: "3:08", musicVideoType: "MUSIC_VIDEO_TYPE_ATV"),
    ]
    let player = PlayerModel(scrobblePreferences: nil, hapticsPreferences: nil, soundPreferences: nil)
    player.volume = 0
    player.autoplay = false
    defer { player.stop() }

    for song in songs {
      let ageRestricted = ["2h8M185Yoeo", "OJmX73wTqzo"].contains(song.videoId)
      player.play(song, context: [song])
      let deadline = ContinuousClock.now.advanced(by: .seconds(30))
      while player.position < 0.5, ContinuousClock.now < deadline {
        if case .failed = player.loadState { break }
        try await Task.sleep(for: .milliseconds(50))
      }
      print("REPORTED_AUDIO_PLAY id=\(song.id) position=\(player.position) state=\(player.loadState)")
      if ageRestricted {
        XCTAssertEqual(player.loadState, .failed(NetworkError.ageRestricted.localizedDescription))
      } else {
        XCTAssertEqual(player.current?.videoId, song.videoId)
        XCTAssertGreaterThanOrEqual(player.position, 0.5, "\(song.title): \(player.playbackDiagnostics)")
        do {
          let stream = try await MusicRepository.shared.stream(song.videoId)
          print("REPORTED_AUDIO_PROFILE id=\(song.id) profile=\(stream.profileID ?? "unknown") mime=\(stream.mime ?? "unknown")")
          XCTAssertEqual(stream.mime?.hasPrefix("audio/mp4"), true)
        } catch {
          XCTFail("\(song.title) direct stream: \(error)")
        }
      }
      player.stop()

      do {
        let url = try await NetworkAudioDownloader.downloadRecording(song, progress: { _ in })
        defer { try? FileManager.default.removeItem(at: url) }
        let audio = try AVAudioFile(forReading: url)
        let duration = Double(audio.length) / audio.processingFormat.sampleRate
        print("REPORTED_AUDIO_DOWNLOAD id=\(song.id) seconds=\(duration)")
        XCTAssertFalse(ageRestricted, "An anonymous download should agree with YouTube's age restriction")
        XCTAssertEqual(duration, song.durationSeconds, accuracy: 3, song.title)
      } catch NetworkError.ageRestricted {
        XCTAssertTrue(ageRestricted, song.title)
        print("REPORTED_AUDIO_DOWNLOAD id=\(song.id) age-restricted")
      } catch {
        XCTFail("\(song.title): \(error)")
      }
    }
  }

  @MainActor
  func testSABRPreviewsForReportedTitlesPlayThroughTheirLastFragment() async throws {
    for videoID in ["Ryg4YV4LmtY", "hpTidiFWepc", "wU26xVT_vBU"] {
      let url = try await NetworkAudioDownloader.downloadSABRPreview(videoID)
      defer { try? FileManager.default.removeItem(at: url) }
      let item = AVPlayerItem(url: url)
      let player = AVPlayer(playerItem: item)
      player.volume = 0
      defer { player.pause() }
      let deadline = ContinuousClock.now.advanced(by: .seconds(10))
      while item.status == .unknown, ContinuousClock.now < deadline {
        try await Task.sleep(for: .milliseconds(50))
      }
      XCTAssertEqual(item.status, .readyToPlay, "\(videoID): \(String(describing: item.error))")
      await player.seek(to: CMTime(seconds: 18.5, preferredTimescale: 600),
        toleranceBefore: .zero, toleranceAfter: .zero)
      player.play()
      while player.currentTime().seconds < 19.1, item.error == nil, ContinuousClock.now < deadline {
        try await Task.sleep(for: .milliseconds(50))
      }
      XCTAssertGreaterThanOrEqual(player.currentTime().seconds, 19.1, videoID)
      XCTAssertNil(item.error, videoID)
    }
  }

  @MainActor
  func testReportedHomeCollectionsStartAndSurviveRapidPlaybackActionsOnThisRuntime() async throws {
    let system = ProcessInfo.processInfo.operatingSystemVersionString
    #if DEBUG
    let configuration = "Debug"
    #else
    let configuration = "Release"
    #endif
    print("REPORTED_COLLECTION_AUDIT os=\(system) configuration=\(configuration)")
    let player = PlayerModel(scrobblePreferences: nil, hapticsPreferences: nil, soundPreferences: nil)
    player.volume = 0
    player.autoplay = false
    defer { player.stop() }
    var largestGap = Duration.zero
    var phase = "startup"
    var gapByPhase: [String: Duration] = [:]
    let heartbeat = Task { @MainActor in
      var previous = ContinuousClock.now
      while !Task.isCancelled {
        do { try await Task.sleep(for: .milliseconds(10)) } catch { return }
        let now = ContinuousClock.now
        let gap = previous.duration(to: now)
        gapByPhase[phase] = max(gapByPhase[phase, default: .zero], gap)
        if gap > max(largestGap, .milliseconds(100)) {
          print("REPORTED_COLLECTION_MAIN_ACTOR_GAP phase=\(phase) elapsed=\(gap)")
        }
        largestGap = max(largestGap, gap)
        previous = now
      }
    }
    defer { heartbeat.cancel() }
    let queries: [(String, SearchFilter)] = [
      ("Pop Motivation", .playlists), ("Wide Open Country", .playlists),
      ("The Lightfoot Sessions", .albums),
    ]
    for (query, filter) in queries {
      phase = "\(query)-search"
      let rows = try await MusicRepository.shared.search(query, filter: filter)
      let items = rows.compactMap { row -> BrowseItem? in
        if case .browse(let item) = row { return item }; return nil
      }
      let item = try XCTUnwrap(items.first { $0.title.localizedCaseInsensitiveCompare(query) == .orderedSame }
        ?? items.first, "No result for reported collection \(query)")
      phase = "\(query)-details"
      let page = try await MusicRepository.shared.detail(item.browseId)
      XCTAssertFalse(page.songs.isEmpty)
      phase = "\(query)-first-play"
      print("REPORTED_COLLECTION_BEFORE_FIRST_PLAY query=\(query) pid=\(ProcessInfo.processInfo.processIdentifier)")
      let start = ContinuousClock.now
      player.playCollection(page)
      let selectionElapsed = start.duration(to: .now)
      XCTAssertNotNil(player.current, "Loaded first page must select immediately")
      let deadline = ContinuousClock.now.advanced(by: .seconds(30))
      while player.loadState != .ready && ContinuousClock.now < deadline {
        if case .failed = player.loadState { break }
        try await Task.sleep(for: .milliseconds(25))
      }
      print("REPORTED_COLLECTION_START query=\(query) id=\(page.browseId) firstPage=\(page.songs.count) continued=\(page.continuation != nil) sync=\(selectionElapsed) elapsed=\(start.duration(to: .now)) state=\(player.loadState) active=\(player.isPlaybackEngineActive)")
      XCTAssertEqual(player.loadState, .ready, player.playbackDiagnostics)
      XCTAssertTrue(player.isPlaybackEngineActive, player.playbackDiagnostics)
      for step in 0..<24 {
        phase = "\(query)-action-\(step)"
        let actionStarted = ContinuousClock.now
        switch step % 6 {
        case 0, 5: player.next()
        case 1: player.previous()
        case 2: player.pause()
        case 3: player.resume()
        default: player.seek(1)
        }
        let actionDuration = actionStarted.duration(to: .now)
        if step == 0 || actionDuration > .milliseconds(50) {
          print("REPORTED_COLLECTION_SLOW_ACTION query=\(query) step=\(step) duration=\(actionDuration)")
        }
        try await Task.sleep(for: .milliseconds([10, 40, 120][step % 3]))
        if step == 0 {
          print("REPORTED_COLLECTION_FIRST_NEXT query=\(query) gap=\(gapByPhase[phase, default: .zero])")
        }
      }
      phase = "\(query)-restart"
      player.playCollection(page)
      let restartDeadline = ContinuousClock.now.advanced(by: .seconds(30))
      while player.loadState != .ready && ContinuousClock.now < restartDeadline {
        if case .failed = player.loadState { break }
        try await Task.sleep(for: .milliseconds(25))
      }
      XCTAssertEqual(player.loadState, .ready, player.playbackDiagnostics)
      XCTAssertTrue(player.isPlaybackEngineActive, player.playbackDiagnostics)
      print("REPORTED_COLLECTION_AFTER query=\(query) actions=24 state=\(player.loadState) maxMainActorGap=\(largestGap)")
      player.stop()
    }
    XCTAssertLessThan(largestGap, .seconds(2), "Interface scheduling stalled during reported collection audit")
  }
  @MainActor
  func testSharedBitChordPoTokenPageActuallyInitializesInTheNativeWebKitHost() async throws {
    let minter = try await WebPoTokenHost.createForAudit()
    defer { minter.close() }
    XCTAssertFalse(minter.isDead)
    XCTAssertFalse(minter.isExpired)
    let token = try await minter.generatePoToken(identifier: "Ryg4YV4LmtY")
    XCTAssertFalse(token.isEmpty)
    let base64 = token.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
    XCTAssertNotNil(Data(base64Encoded: base64))
    print("SHARED_POTOKEN_WEBKIT initialized=true tokenBytes=\(token.utf8.count)")
  }

  func testBoyfriendNativeStreamDownloadsTheCompleteRecordingUsingAndroidRanges() async throws {
    let stream = try await MusicRepository.shared.stream("Ryg4YV4LmtY")
    print("BOYFRIEND_NATIVE profile=\(stream.profileID ?? "nil") bytes=\(stream.contentLength ?? -1) chunk=\(stream.rangeChunkSize ?? -1)")
    let file = try await NetworkAudioDownloader.downloadAndroidRanges(stream, videoId: "Ryg4YV4LmtY", progress: nil)
    defer { try? FileManager.default.removeItem(at: file) }
    let audio = try AVAudioFile(forReading: file)
    let seconds = Double(audio.length) / audio.processingFormat.sampleRate
    XCTAssertEqual(seconds, 153, accuracy: 3, "The native Android-range path must deliver the entire recording")
  }

  @MainActor
  func testMerryChristmasStartsFromItsAlbumAndDownloadsToTheEnd() async throws {
    print("MERRY_CHRISTMAS_TEST signedIn=\(YouTubeAccountSession.current?.canSignRequests == true)")
    let tracks = try await MusicRepository.shared.search("All I Want for Christmas Is You Mariah Carey", filter: .songs)
      .compactMap(\.track)
    let hit = try XCTUnwrap(tracks.first {
      $0.title.caseInsensitiveCompare("All I Want for Christmas Is You") == .orderedSame
        && $0.artist.localizedCaseInsensitiveContains("Mariah Carey") && $0.albumBrowseId != nil
    })
    let album = try await MusicRepository.shared.detail(XCTUnwrap(hit.albumBrowseId))
    let song = try XCTUnwrap(album.songs.first { $0.id == hit.id || ($0.title == hit.title && $0.artist == hit.artist) })
    if let cached = AudioCacheStore().file(for: song.id) {
      try FileManager.default.removeItem(at: cached)
    }
    let player = PlayerModel(scrobblePreferences: nil, hapticsPreferences: nil, soundPreferences: nil)
    player.volume = 0
    player.autoplay = false
    defer { player.stop() }
    player.play(song, context: [song])
    let deadline = ContinuousClock.now.advanced(by: .seconds(60))
    while player.position < 1 || player.isPreparingFullNetworkAudio {
      if case .failed = player.loadState { break }
      if ContinuousClock.now >= deadline { break }
      try await Task.sleep(for: .milliseconds(100))
    }
    XCTAssertEqual(player.current?.id, song.id)
    XCTAssertEqual(player.loadState, .ready, player.playbackDiagnostics)
    XCTAssertGreaterThanOrEqual(player.position, 1)
    XCTAssertFalse(player.isPreparingFullNetworkAudio)
    let url = try await NetworkAudioDownloader.downloadRecording(song, progress: { _ in })
    defer { try? FileManager.default.removeItem(at: url) }
    let file = try AVAudioFile(forReading: url)
    XCTAssertGreaterThan(song.durationSeconds, 200)
    XCTAssertEqual(Double(file.length) / file.processingFormat.sampleRate, song.durationSeconds, accuracy: 3)
  }

  @MainActor
  func testStartupTimingOfKnownOfficialRecordingsWithTheSharedBackend() async throws {
    try AudioCacheStore().clear()
    let songs = [
      Song(videoId: "Ryg4YV4LmtY", title: "Boyfriend", artist: "Dove Cameron", durationText: "2:33",
        albumName: "Boyfriend - Single", videoThumbnail: false, isExplicit: true, musicVideoType: "MUSIC_VIDEO_TYPE_ATV"),
      Song(videoId: "hpTidiFWepc", title: "DEHORS DANS LA NIGHT", artist: "Laylow", durationText: "4:17",
        albumName: "TRINITY", videoThumbnail: false, isExplicit: true, musicVideoType: "MUSIC_VIDEO_TYPE_ATV"),
      Song(videoId: "wU26xVT_vBU", title: "One More Time", artist: "Daft Punk", durationText: "5:20",
        albumName: "Discovery", videoThumbnail: false, isExplicit: false, musicVideoType: "MUSIC_VIDEO_TYPE_ATV")
    ]
    for song in songs {
      let player = PlayerModel(scrobblePreferences: nil, hapticsPreferences: nil, soundPreferences: nil)
      let started = ContinuousClock.now
      player.play(song, context: [song])
      let deadline = started.advanced(by: .seconds(30))
      while player.position < 0.1 && ContinuousClock.now < deadline {
        if case .failed = player.loadState { break }
        try await Task.sleep(for: .milliseconds(25))
      }
      let elapsed = started.duration(to: .now)
      print("NETWORK_STARTUP id=\(song.id) elapsed=\(elapsed) position=\(player.position) state=\(player.loadState)")
      XCTAssertTrue(player.isPlaybackEngineActive, player.playbackDiagnostics)
      XCTAssertEqual(player.loadState, .ready, player.playbackDiagnostics)
      XCTAssertGreaterThan(player.position, 0.09)
      XCTAssertEqual(player.current?.id, song.id)
      player.stop()
    }
  }

  @MainActor
  func testBoyfriendKeepsPlayingTheSameRecordingPastTheReportedFreezeAndToItsEnd() async throws {
    try AudioCacheStore().clear()
    let song = Song(videoId: "Ryg4YV4LmtY", title: "Boyfriend", artist: "Dove Cameron",
      durationText: "2:33", albumName: "Boyfriend - Single", albumBrowseId: "MPREb_QyZKevjm5FL",
      videoThumbnail: false, isExplicit: true, musicVideoType: "MUSIC_VIDEO_TYPE_ATV")
    let player = PlayerModel(scrobblePreferences: nil, hapticsPreferences: nil, soundPreferences: nil)
    defer { player.stop() }
    player.play(song, context: [song])
    let started = ContinuousClock.now
    let deadline = started.advanced(by: .seconds(210))
    var samples: [(Double, Double)] = []
    while player.position < 149 && ContinuousClock.now < deadline {
      let elapsed = started.duration(to: .now).components
      let seconds = Double(elapsed.seconds) + Double(elapsed.attoseconds) / 1e18
      samples.append((seconds, player.position))
      print("BOYFRIEND_CONTINUITY elapsed=\(seconds) position=\(player.position) state=\(player.loadState) warming=\(player.isPreparingFullNetworkAudio)")
      if case .failed = player.loadState { break }
      try await Task.sleep(for: .seconds(1))
    }
    XCTAssertEqual(player.current?.id, song.id)
    XCTAssertGreaterThan(player.position, 148, player.playbackDiagnostics)
    XCTAssertEqual(player.loadState, .ready, player.playbackDiagnostics)
    XCTAssertFalse(player.isPreparingFullNetworkAudio)
    let pauses = zip(samples, samples.dropFirst()).filter { a, b in a.1 > 1 && b.0 - a.0 < 2 && b.1 - a.1 < 0.1 }
    XCTAssertTrue(pauses.isEmpty, "Playback stalled after its first audio: \(pauses)")
  }

  @MainActor
  func testLaylowReportedTrackStartsAndAdvancesWithoutSessionParameterErrors() async throws {
    let song = Song(videoId: "hpTidiFWepc", title: "DEHORS DANS LA NIGHT", artist: "Laylow",
      durationText: "4:17", albumName: "TRINITY", albumBrowseId: "MPREb_n6O0B5kdzXZ",
      artistBrowseId: "UCv_0Uj-8YlvyqBpARg4r1qw", videoThumbnail: false,
      isExplicit: true, musicVideoType: "MUSIC_VIDEO_TYPE_ATV")
    let player = PlayerModel(scrobblePreferences: nil, hapticsPreferences: nil, soundPreferences: nil)
    defer { player.stop() }
    player.play(song, context: [song])
    let deadline = ContinuousClock.now.advanced(by: .seconds(30))
    while ContinuousClock.now < deadline {
      if case .failed = player.loadState { break }
      if player.isPlaybackEngineActive && player.position > 0.2 { break }
      try await Task.sleep(for: .milliseconds(100))
    }
    XCTAssertEqual(player.loadState, .ready, player.playbackDiagnostics)
    XCTAssertTrue(player.isPlaybackEngineActive, player.playbackDiagnostics)
    XCTAssertGreaterThan(player.position, 0.2)
    XCTAssertEqual(player.current?.title, song.title)
    print("REPORTED_TRACK_PLAYBACK id=\(song.id) state=\(player.loadState) position=\(player.position) session=\(AVAudioSession.sharedInstance().categoryOptions.rawValue)")
  }

  @MainActor
  func testKnownNetworkRecordingAdvancesAfterTheAudioSessionCorrection() async throws {
    let results = try await MusicRepository.shared.search("Daft Punk One More Time", filter: .songs)
    let song = try XCTUnwrap(results.compactMap(\.track).first)
    let player = PlayerModel(scrobblePreferences: nil, hapticsPreferences: nil, soundPreferences: nil)
    defer { player.stop() }
    player.play(song, context: [song])
    let deadline = ContinuousClock.now.advanced(by: .seconds(30))
    while player.position < 2 && ContinuousClock.now < deadline {
      if case .failed = player.loadState { break }
      try await Task.sleep(for: .milliseconds(100))
    }
    XCTAssertEqual(player.loadState, .ready, player.playbackDiagnostics)
    XCTAssertTrue(player.isPlaybackEngineActive, player.playbackDiagnostics)
    XCTAssertGreaterThan(player.position, 1)
    print("REAL_NETWORK_PLAYBACK id=\(song.id) position=\(player.position) state=\(player.loadState)")
  }

  @MainActor
  func testDynastyByMiiaRetainsWordTimingsAndItsHeldWordHalo() async throws {
    let song = Song(videoId: "7HYYZb7Dcb0", title: "Dynasty", artist: "Miia", durationText: "3:46",
      albumName: "Dynasty - Single", albumBrowseId: "MPREb_sTjpLPC9UaG", artistBrowseId: "UC3iCkZqzaGy-EB7T2sOyboA",
      videoThumbnail: false, isExplicit: false, musicVideoType: "MUSIC_VIDEO_TYPE_ATV")
    let lines = try await LyricsRepository.shared.lyrics(for: song)
    let held = lines.flatMap { line in line.words.filter { $0.end - $0.start >= 1.4 }.map { (line, $0) } }
      .sorted { $0.1.end - $0.1.start > $1.1.end - $1.1.start }
    let first = try XCTUnwrap(held.first, "Dynasty needs real held-word timing before its existing halo can animate")
    var maximumAlpha = 0
    for (line, word) in held.prefix(8) {
      let view = SweptLyricUIView()
      view.configure(identity: UUID(), text: line.text, words: line.words, size: 34, alignEnd: line.alignedEnd)
      view.frame = CGRect(origin: .zero, size: view.measure(width: 350))
      view.layoutIfNeeded(); view.renderPass = .glow
      let format = UIGraphicsImageRendererFormat(); format.scale = 1
      for step in 1...9 {
        view.position = word.start + (word.end - word.start) * Double(step) / 10
        let image = UIGraphicsImageRenderer(size: view.bounds.size, format: format).image { _ in view.draw(view.bounds) }
        if let data = image.cgImage?.dataProvider?.data {
          let bytes = data as Data
          maximumAlpha = max(maximumAlpha, stride(from: 3, to: bytes.count, by: 4).reduce(0) { $0 + Int(bytes[$1]) })
        }
      }
    }
    XCTAssertGreaterThan(maximumAlpha, 1000, "The unchanged renderer must still paint Dynasty’s held-word halo")
    let dump: [String: Any] = [
      "recording": ["id": song.id, "title": song.title, "artist": song.artist, "duration": song.durationSeconds],
      "wordLineCount": lines.filter { !$0.words.isEmpty }.count,
      "source": first.0.source ?? "unknown", "maximumHaloAlpha": maximumAlpha,
      "heldWords": held.prefix(24).map { line, word in
        ["line": line.text, "word": word.text, "start": word.start, "end": word.end] as [String: Any]
      }
    ]
    let data = try JSONSerialization.data(withJSONObject: dump, options: [.prettyPrinted, .sortedKeys])
    let file = FileManager.default.temporaryDirectory.appendingPathComponent("dynasty-halo-audit.json")
    try data.write(to: file)
    let attachment = XCTAttachment(data: data, uniformTypeIdentifier: "public.json")
    attachment.name = "Dynasty recording word timing and halo audit"; attachment.lifetime = .keepAlways; add(attachment)
    print("DYNASTY_HALO id=\(song.id) source=\(first.0.source ?? "unknown") wordLines=\(lines.filter { !$0.words.isEmpty }.count) heldWords=\(held.count) alpha=\(maximumAlpha) audit=\(file.path)")
  }

  func testKnownMusicVideosResolveToOfficialAudioBeforePlayback() async throws {
    for query in ["Blinding Lights The Weeknd", "God's Plan Drake"] {
      let videos = try await MusicRepository.shared.search(query, filter: .videos).compactMap(\.track)
      let clip = try XCTUnwrap(videos.first { $0.musicVideoType == "MUSIC_VIDEO_TYPE_OMV" })
      let audio = try await MusicRepository.shared.preferredPlaybackSong(clip)
      print("AUDIO_EDITION query=\(query) clip=\(clip.id) audio=\(audio.id) title=\(audio.title) artist=\(audio.artist) type=\(audio.musicVideoType ?? "nil")")
      XCTAssertNotEqual(audio.id, clip.id)
      XCTAssertFalse(audio.isMusicVideo)
      XCTAssertTrue(audio.isOfficialAudio || audio.albumBrowseId?.hasPrefix("MPRE") == true)
      XCTAssertGreaterThan(audio.durationSeconds, 0)
    }
  }
  func testArtistDiscographyUsesItsFullGridBeyondTheCarousel() async throws {
    let artist = try await MusicRepository.shared.detail("UCNtnahx4Z3CW_JMLDYzBGZg")
    let preview = try XCTUnwrap(artist.sections.first { $0.moreEndpoint?.id.hasPrefix("MPAD") == true })
    let full = try await MusicRepository.shared.catalogueShelf(try XCTUnwrap(preview.moreEndpoint))
    XCTAssertGreaterThan(full.items.count, preview.items.count)
    XCTAssertTrue(preview.items.allSatisfy { item in full.items.contains { $0.id == item.id } })
    XCTAssertTrue(full.items.allSatisfy { $0.browseId?.hasPrefix("MPRE") == true && $0.videoId == nil })
    XCTAssertTrue(full.items.allSatisfy { $0.thumbnailURL != nil })
    print("ARTIST_FULL_DISCOGRAPHY preview=\(preview.items.count) full=\(full.items.count)")
  }
  func testArtistFullTopSongsLoadsBeyondThePreviewAndKeepsTrackDestinations() async throws {
    let artist = try await MusicRepository.shared.detail("UCNtnahx4Z3CW_JMLDYzBGZg")
    let endpoint = try XCTUnwrap(artist.artistSongsEndpoint)
    let full = try await MusicRepository.shared.detail(endpoint.id, params: endpoint.params)
    XCTAssertGreaterThan(full.songs.count, artist.songs.count)
    XCTAssertTrue(artist.songs.allSatisfy { preview in full.songs.contains { $0.id == preview.id } })
    XCTAssertTrue(full.songs.allSatisfy { $0.artistBrowseId != nil && $0.artist.localizedCaseInsensitiveContains(artist.title) },
      "Collaborations retain their actual primary artist and the full credited names")
    XCTAssertTrue(full.songs.allSatisfy { $0.albumBrowseId != nil && $0.thumbnailURL != nil })
    XCTAssertEqual(Set(full.songs.map(\.id)).count, full.songs.count)
    print("ARTIST_FULL_SONGS preview=\(artist.songs.count) full=\(full.songs.count) endpoint=\(endpoint.id) params=\(endpoint.params ?? "")")
  }
  func testColbyArtistArtworkMatchesTheYouTubeMusicArtistWithoutChangingItsTracks() async throws {
    let results = try await MusicRepository.shared.search("colby!", filter: .artists)
    let artist = try XCTUnwrap(results.compactMap { row -> BrowseItem? in
      guard case .browse(let item) = row, item.kind == .artist,
        ArtistArtworkRepository.identity(item.title) == ArtistArtworkRepository.identity("colby!") else { return nil }
      return item
    }.first)
    let page = try await MusicRepository.shared.detail(artist.browseId)
    let trackIDs = page.songs.map(\.id)
    let resolved = await ArtistArtworkRepository.shared.artwork(for: page)
    let artwork = try XCTUnwrap(resolved)
    XCTAssertEqual(artwork.artistID, "1745022764")
    XCTAssertEqual(artwork.name, "colby!")
    XCTAssertNotNil(artwork.videoURL)
    XCTAssertNotNil(artwork.logoURL)
    XCTAssertEqual(page.songs.map(\.id), trackIDs)
  }
  func testCryForMeFromArtistAlbumKeepsItsSleeve() async throws {
    let results = try await MusicRepository.shared.search("The Weeknd", filter: .artists)
    let artist = try XCTUnwrap(results.compactMap { row -> BrowseItem? in
      if case .browse(let item) = row, item.kind == .artist,
        item.title.caseInsensitiveCompare("The Weeknd") == .orderedSame { return item }
      return nil
    }.first)
    let artistPage = try await MusicRepository.shared.detail(artist.browseId)
    let album = try XCTUnwrap(artistPage.sections.flatMap(\.items).first {
      $0.title.localizedCaseInsensitiveContains("Hurry Up Tomorrow") && $0.browseId != nil
    })
    let page = try await MusicRepository.shared.detail(try XCTUnwrap(album.browseId))
    let song = try XCTUnwrap(page.songs.first {
      $0.title.caseInsensitiveCompare("Cry For Me") == .orderedSame
    })
    print("ARTIST_ALBUM_CRY artist=\(artist.browseId) album=\(page.browseId) track=\(song.videoId) sleeve=\(song.thumbnailURL?.absoluteString ?? "nil")")
    let sleeve = try XCTUnwrap(song.thumbnailURL)
    let (data, response) = try await URLSession.shared.data(from: sleeve.artworkAt(1200))
    XCTAssertEqual((response as? HTTPURLResponse)?.statusCode, 200)
    XCTAssertNotNil(UIImage(data: data))
    XCTAssertTrue(page.songs.allSatisfy { $0.thumbnailURL != nil })
  }
  func testGodsPlanSearchPrefersTheExplicitDrakeRecording() async throws {
    let songs = try await MusicRepository.shared.search("God's Plan Drake", filter: .songs)
      .compactMap(\.track)
    print("GODS_PLAN_EDITIONS \(songs.prefix(8).map { [$0.videoId, $0.title, $0.artist, $0.albumName ?? "", $0.durationText ?? "", String(describing: $0.isExplicit)] })")
    let selected = try XCTUnwrap(songs.first {
      $0.title == "God's Plan" && $0.artist == "Drake"
    })
    XCTAssertEqual(selected.isExplicit, true)
    let preferred = try await MusicRepository.shared.preferredPlaybackSong(selected)
    XCTAssertEqual(preferred.videoId, selected.videoId)
    XCTAssertEqual(preferred.artist, "Drake")
    XCTAssertEqual(preferred.isExplicit, true)
    if let clean = songs.first(where: {
      $0.title == "God's Plan" && $0.artist == "Drake" && $0.isExplicit != true
    }) {
      let upgraded = try await MusicRepository.shared.preferredPlaybackSong(clean)
      XCTAssertEqual(upgraded.videoId, selected.videoId,
        "An album/playlist selection must upgrade the clean edition before starting audio")
    }
  }

  func testNatalieReferenceRetainsItsCatalogIdentityAndAvailableTiming() async throws {
    let songs = try await MusicRepository.shared.search(
      "any1 but myself Natalie Jane", filter: .songs
    )
    .compactMap(\.track)
    let song = try XCTUnwrap(
      songs.first {
        $0.artist.localizedCaseInsensitiveContains("Natalie Jane")
          && $0.title.localizedCaseInsensitiveContains("any1 but myself")
      })
    let lines = try await LyricsRepository().lyrics(for: song)
    print(
      "NATALIE_REFERENCE id=\(song.videoId) duration=\(song.durationText ?? "") source=\(lines.first?.source ?? "") lines=\(lines.count) words=\(lines.flatMap(\.words).count)"
    )
    print(
      "NATALIE_REFERENCE_CLOCK \(lines.prefix(12).map { [$0.time, $0.end, Double($0.words.count)] })"
    )
    XCTAssertGreaterThan(lines.count, 10)
    XCTAssertTrue(lines.contains { $0.time > 0 })
    XCTAssertTrue(lines.contains { $0.text.localizedCaseInsensitiveContains("ceiling") })
  }
  @MainActor
  func testLetHimGoStartsNeutralAndKeepsItsSelectedRecording() async throws {
    let songs = try await MusicRepository.shared.search(
      "Let Him Go Denon Reed Cru2", filter: .songs
    )
    .compactMap(\.track)
    print("LET_HIM_GO_RESULTS \(songs.prefix(5).map { [$0.videoId, $0.title, $0.artist] })")
    let song = try XCTUnwrap(
      songs.first {
        $0.videoId == "qDe7Pv3u_34"
      })
    let player = PlayerModel()
    player.resetSound()
    defer {
      player.stop()
      player.resetSound()
    }
    player.play(song, context: songs)
    XCTAssertTrue(
      player.showsPlayingIndicator, "Selection should keep its playback intent while resolving")
    let deadline = ContinuousClock.now.advanced(by: .seconds(12))
    while (!player.isPlaybackEngineActive || player.position < 0.1)
      && ContinuousClock.now < deadline
    {
      try await Task.sleep(for: .milliseconds(100))
    }
    XCTAssertEqual(player.loadState, .ready)
    XCTAssertTrue(player.isPlaybackEngineActive, player.playbackDiagnostics)
    XCTAssertEqual(player.current?.videoId, song.videoId)
    XCTAssertEqual(player.pitch, 0)
    XCTAssertEqual(player.appliedPitchCents, 0)
    XCTAssertEqual(player.appliedPlaybackRate, 1)
    player.pitch = 1
    XCTAssertEqual(player.appliedPitchCents, 100)
    player.pitch = 0
    XCTAssertEqual(player.appliedPitchCents, 0)
    let before = player.position
    try await Task.sleep(for: .milliseconds(500))
    XCTAssertGreaterThan(player.position, before)
    XCTAssertTrue(player.showsPlayingIndicator)
    player.pause()
    XCTAssertFalse(player.showsPlayingIndicator)
  }

  func testMixedSearchAndVideoFilterUseAndroidCategories() async throws {
    let mixed = try await MusicRepository.shared.searchPage(
      "Blinding Lights The Weeknd", filter: .all)
    let songs = mixed.rows.compactMap(\.track)
    XCTAssertFalse(songs.isEmpty)
    XCTAssertTrue(songs.contains { $0.artist == "The Weeknd" && $0.title == "Blinding Lights" })
    XCTAssertTrue(songs.allSatisfy { $0.videoThumbnail != true })
    XCTAssertTrue(
      mixed.rows.contains {
        if case .browse(let item) = $0 { return item.kind == .artist && item.title == "The Weeknd" }
        return false
      })
    let videos = try await MusicRepository.shared.search(
      "Blinding Lights The Weeknd", filter: .videos
    )
    .compactMap(\.track)
    XCTAssertFalse(videos.isEmpty)
    XCTAssertTrue(videos.allSatisfy { $0.videoThumbnail == true })
  }

  @MainActor
  func testSearchRadioKeepsTheSelectedRecordingAtTheHead() async throws {
    let results = try await MusicRepository.shared.search(
      "Blinding Lights The Weeknd", filter: .songs)
    let song = try XCTUnwrap(
      results.compactMap(\.track).first {
        $0.artist == "The Weeknd" && $0.title == "Blinding Lights"
      })
    let player = PlayerModel()
    defer { player.stop() }
    player.playRadio(song, source: "Search")
    XCTAssertEqual(player.queue.map(\.id), [song.id])
    let deadline = ContinuousClock.now.advanced(by: .seconds(8))
    while player.queue.count < 2 && ContinuousClock.now < deadline {
      try await Task.sleep(for: .milliseconds(100))
    }
    XCTAssertGreaterThan(player.queue.count, 1)
    XCTAssertEqual(player.current?.id, song.id)
    XCTAssertEqual(player.queue.first?.id, song.id)
    XCTAssertEqual(player.index, 0)
    XCTAssertEqual(player.queue.count, Set(player.queue.map(\.id)).count)
  }

  func testSearchReferenceArtistAndLyricsStayOnOriginalRecording() async throws {
    let results = try await MusicRepository.shared.search(
      "Blinding Lights The Weeknd", filter: .songs)
    let raw = try await InnertubeClient.shared.search("Blinding Lights The Weeknd", filter: .songs)
    if let row = raw.values(named: "musicResponsiveListItemRenderer").first(where: {
      $0.firstString(named: "videoId") == "J7p4bzqLvCw"
    }) {
      let columns =
        row["flexColumns"]?.array?.compactMap {
          $0["musicResponsiveListItemFlexColumnRenderer"]?["text"]?.text()
        } ?? []
      let fixed =
        row["fixedColumns"]?.array?.compactMap {
          $0["musicResponsiveListItemFixedColumnRenderer"]?["text"]?.text()
        } ?? []
      print(
        "SEARCH_ROW_METADATA columns=\(columns) fixed=\(fixed) length=\(row["lengthText"]?.text() ?? "nil")"
      )
    }
    let songs = results.compactMap { result -> Song? in
      if case .song(let song) = result { return song }
      return nil
    }
    for song in songs.prefix(12) {
      print("SEARCH_IDENTITY_CHECK \(song.videoId) artist=\(song.artist) title=\(song.title)")
    }
    let original = try XCTUnwrap(
      songs.first {
        $0.artist.localizedCaseInsensitiveContains("weeknd")
          && $0.title.localizedCaseInsensitiveContains("blinding")
      })
    XCTAssertEqual(
      original.durationSeconds, 202, accuracy: 2,
      "Search metadata must retain the catalogue duration")
    let lines = try await LyricsRepository().lyrics(for: original)
    print(
      "LYRICS_IDENTITY_CHECK artist=\(original.artist) album=\(original.albumName ?? "nil") duration=\(original.durationText ?? "nil") source=\(lines.first?.source ?? "nil") lineCount=\(lines.count)"
    )
    let words = lines.flatMap(\.words).map(\.text).joined(separator: " ")
    print(
      "LYRICS_IDENTITY_WORD_CHECK expectedFragment=\(words.localizedCaseInsensitiveContains("tryna call")) textSpaces=\(lines.reduce(0) { $0 + $1.text.filter { $0 == " " }.count }) wordCount=\(lines.flatMap(\.words).count)"
    )
    XCTAssertTrue(
      lines.map(\.text).joined(separator: " ").localizedCaseInsensitiveContains("tryna call"),
      "Search track did not receive the original recording's lyrics")
  }
  func testCanvasChainPreservesReferenceCatalogueIdentity() async throws {
    let rows = try await MusicRepository.shared.radio("fHI8X4OXluQ")
    guard let song = rows.first(where: { $0.videoId == "fHI8X4OXluQ" }) else {
      return XCTFail("Reference recording missing from its radio")
    }
    let artwork = await CanvasRepository().canvas(for: song)
    print(
      "CANVAS_CHAIN_CHECK requestedAlbum=\(song.albumName ?? "nil"), selectedAlbum=\(artwork?.album ?? "nil")"
    )
    XCTAssertNotNil(artwork)
    XCTAssertTrue(artwork?.matches(song) == true)
  }
  @MainActor
  func testManualLyricsProviderSwitchKeepsCachedWordsAndResetsForNextTrack() async throws {
    let stateURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let app = AppModel(stateURL: stateURL)
    app.settings.lyricsSources = [LyricsSource.bini.rawValue]
    let song = Song(
      videoId: "fHI8X4OXluQ", title: "Blinding Lights", artist: "The Weeknd",
      durationText: "3:22", albumName: "After Hours")
    await app.loadLyrics(for: song)
    XCTAssertEqual(app.currentLyricsSource, .bini)
    let originalWords = app.playerLyrics.filter { !$0.isGap }.map(\.id)
    await app.selectLyricsProvider(.lrc, for: song)
    XCTAssertEqual(app.currentLyricsSource, .lrc)
    XCTAssertEqual(app.lyricsProviderStates[.lrc], .found)
    await app.selectLyricsProvider(.bini, for: song)
    XCTAssertEqual(app.currentLyricsSource, .bini)
    XCTAssertEqual(app.playerLyrics.filter { !$0.isGap }.map(\.id), originalWords)
    await app.loadLyrics(for: nil)
    XCTAssertNil(app.currentLyricsSource)
    XCTAssertTrue(app.lyricsProviderStates.isEmpty)
    app.settings.syncedLyrics = false
    await app.loadLyrics(for: song)
    XCTAssertTrue(app.playerLyrics.isEmpty)
    XCTAssertTrue(app.lyricsProviderStates.isEmpty, "Switching lyrics off must contact no provider")
  }
  func testReferenceTrackAcrossIndividualLyricsProviders() async throws {
    let song = Song(
      videoId: "fHI8X4OXluQ", title: "Blinding Lights", artist: "The Weeknd",
      durationText: "3:22", albumName: "After Hours")
    let counts = await withTaskGroup(of: Int.self, returning: [Int].self) { group in
      for source in LyricsSource.allCases {
        group.addTask {
          let rows = (try? await LyricsRepository().lyrics(for: song, sources: [source])) ?? []
          let wordLines = rows.filter { !$0.words.isEmpty }.count
          print("LYRICS_PROVIDER_CHECK \(source.rawValue): lines=\(rows.count), words=\(wordLines)")
          for word in rows.flatMap(\.words) {
            XCTAssertTrue(word.start.isFinite && word.end.isFinite && word.end >= word.start)
          }
          return wordLines
        }
      }
      var results: [Int] = []
      for await result in group { results.append(result) }
      return results
    }
    XCTAssertEqual(counts.count, 16)
    XCTAssertTrue(counts.contains { $0 > 0 }, "At least one real source must provide word timings")
  }
  func testAdeleReferenceChorusRetainsTheRecordingAndHeldWordTiming() async throws {
    let results = try await MusicRepository.shared.search(
      "Rolling in the Deep Adele", filter: .songs)
    let song = try XCTUnwrap(
      results.compactMap(\.track).first {
        $0.artist.localizedCaseInsensitiveContains("Adele")
          && $0.title.localizedCaseInsensitiveContains("Rolling in the Deep")
      })
    let lines = try await LyricsRepository().lyrics(for: song)
    let chorus = try XCTUnwrap(
      lines.first {
        $0.text.localizedCaseInsensitiveContains("could")
          && $0.text.localizedCaseInsensitiveContains("all")
          && !$0.words.isEmpty
      })
    let held = try XCTUnwrap(
      chorus.words.last {
        $0.text.trimmingCharacters(in: .punctuationCharacters.union(.whitespacesAndNewlines))
          .lowercased() == "all"
      })
    XCTAssertGreaterThan(held.end - held.start, 1)
    let relevant = lines.filter { line in
      ["fire", "could", "deep", "heart", "beat"].contains {
        line.text.localizedCaseInsensitiveContains($0)
      } && !line.words.isEmpty
    }.prefix(16)
    let dump: [String: Any] = [
      "recording": [
        "id": song.id, "title": song.title, "artist": song.artist,
        "duration": song.durationSeconds,
      ],
      "lines": relevant.map { line -> [String: Any] in
        [
          "time": line.time, "text": line.text, "source": line.source ?? "",
          "words": line.words.map { ["start": $0.start, "end": $0.end, "text": $0.text] },
        ]
      },
    ]
    let data = try JSONSerialization.data(withJSONObject: dump, options: [.sortedKeys])
    print("ADELE_REFERENCE_TIMINGS " + String(decoding: data, as: UTF8.self))
  }

  func testReferenceTrackReceivesRealWordTimedLyrics() async throws {
    let song = Song(
      videoId: "fHI8X4OXluQ", title: "Blinding Lights (Official Audio)", artist: "The Weeknd",
      thumbnailURL: nil, durationText: "3:22", albumName: "After Hours")
    let lines = try await LyricsRepository.shared.lyrics(for: song)
    XCTAssertFalse(lines.isEmpty)
    XCTAssertTrue(
      lines.contains { !$0.words.isEmpty }, "The reference track must retain real word timings")
    XCTAssertTrue(lines.contains { $0.time > 0 })
    XCTAssertNotNil(lines.first?.source)
  }

  func testAppleCanvasResolvesReferenceTrack() async throws {
    let song = Song(
      videoId: "fHI8X4OXluQ", title: "Blinding Lights (Official Audio)", artist: "The Weeknd",
      thumbnailURL: nil, durationText: "3:22", albumName: "After Hours", albumBrowseId: nil,
      artistBrowseId: nil, localFile: nil)
    let artwork = await AppleCanvasSource.shared.canvas(for: song)
    XCTAssertNotNil(artwork, "Android logs confirm Apple motion artwork for this reference track")
    XCTAssertEqual(artwork?.url.scheme, "https")
  }

  func testSearchAndResolveExactNetworkTrack() async throws {
    let results = try await MusicRepository.shared.search("Daft Punk One More Time", filter: .songs)
    guard
      case .song(let song) = results.first(where: {
        if case .song = $0 { return true }
        return false
      })
    else {
      return XCTFail("YouTube Music search returned no song")
    }
    let stream = try await MusicRepository.shared.stream(song.videoId)
    XCTAssertTrue(
      stream.mime?.contains("audio/mp4") == true, "resolved mime was \(stream.mime ?? "nil")")
    XCTAssertEqual(song.videoId.count, 11)
    XCTAssertGreaterThan(stream.bitrate, 0)
    var request = URLRequest(url: stream.url)
    request.setValue("bytes=0-", forHTTPHeaderField: "Range")
    request.setValue("bytes=0-65535", forHTTPHeaderField: "Range")
    stream.headers.forEach { request.setValue($0.value, forHTTPHeaderField: $0.key) }
    let (data, response) = try await URLSession.shared.data(for: request)
    let status = (response as? HTTPURLResponse)?.statusCode ?? -1
    XCTAssertTrue([200, 206].contains(status), "full audio response was \(status)")
    XCTAssertGreaterThan(data.count, 1024)
  }
  func testResolvedNetworkAudioIsNativelyDecodable() async throws {
    let results = try await MusicRepository.shared.search("Daft Punk One More Time", filter: .songs)
    guard case .song(let song) = results.first else { return XCTFail("No network song") }
    let stream = try await MusicRepository.shared.stream(song.videoId)
    let temporary = try await NetworkAudioDownloader.download(stream, videoId: song.videoId)
    let target = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
      .appendingPathExtension("m4a")
    try FileManager.default.moveItem(at: temporary, to: target)
    defer { try? FileManager.default.removeItem(at: target) }
    let file = try AVAudioFile(forReading: target)
    XCTAssertGreaterThan(file.length, 0)
  }

  func testNetworkMetadataNeverUsesPlaceholderTitles() async throws {
    let shelves = try await MusicRepository.shared.home()
    let items = shelves.flatMap(\.items)
    XCTAssertGreaterThan(items.count, 10)
    let invalidItems = items.filter {
      $0.title.isEmpty || $0.title.localizedCaseInsensitiveContains("unknown")
    }
    XCTAssertTrue(invalidItems.isEmpty, "invalid home titles: \(invalidItems.map(\.title))")

    let results = try await MusicRepository.shared.search("Billie Eilish", filter: .songs)
    let songs = results.compactMap { result -> Song? in
      if case .song(let song) = result { return song }
      return nil
    }
    XCTAssertFalse(songs.isEmpty)
    XCTAssertFalse(
      songs.contains { $0.title.isEmpty || $0.title.localizedCaseInsensitiveContains("unknown") },
      "titles: \(songs.map(\.title))")
    XCTAssertFalse(
      songs.contains { $0.artist.isEmpty || $0.artist.localizedCaseInsensitiveContains("unknown") },
      "artists: \(songs.map(\.artist))")
  }

  func testNetworkAlbumTracksInheritRealMetadata() async throws {
    let results = try await MusicRepository.shared.search("Daft Punk Discovery", filter: .albums)
    guard case .browse(let album) = results.first else { return XCTFail("No network album") }
    let page = try await MusicRepository.shared.detail(album.browseId)
    XCTAssertFalse(page.title.isEmpty)
    XCTAssertFalse(page.songs.isEmpty)
    XCTAssertFalse(
      page.songs.contains { song in
        song.title.isEmpty || song.artist.isEmpty
          || song.title.localizedCaseInsensitiveContains("unknown")
          || song.artist.localizedCaseInsensitiveContains("unknown")
      }, "album rows: \(page.songs.map { "\($0.title) - \($0.artist)" })")
  }

  @MainActor
  func testColdNetworkPlaybackStartsBeforeFullDownload() async throws {
    let cache = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
      .appendingPathComponent("Audio")
    try? FileManager.default.removeItem(at: cache)
    let results = try await MusicRepository.shared.search(
      "The Weeknd Blinding Lights", filter: .songs)
    guard case .song(let song) = results.first else { return XCTFail("No song to play") }
    let player = PlayerModel()
    defer { player.stop() }
    let clock = ContinuousClock()
    let started = clock.now
    player.play(song, context: [song])
    while (!player.isPlaybackEngineActive || player.loadState != .ready)
      && started.duration(to: clock.now) < .seconds(4)
    {
      try await Task.sleep(for: .milliseconds(100))
    }
    let engineElapsed = started.duration(to: clock.now)
    XCTAssertTrue(
      player.isPlaybackEngineActive,
      "network audio engine never started: \(player.playbackDiagnostics)")
    XCTAssertEqual(player.loadState, .ready)
    XCTAssertLessThan(engineElapsed, .seconds(4), "cold engine startup took \(engineElapsed)")
    let renderDeadline = clock.now.advanced(by: .seconds(8))
    while player.position <= 0.05 && clock.now < renderDeadline {
      try await Task.sleep(for: .milliseconds(100))
    }
    XCTAssertGreaterThan(
      player.position, 0.05, "network playback never advanced: \(player.playbackDiagnostics)")
    XCTAssertEqual(MPNowPlayingInfoCenter.default().nowPlayingInfo?[MPMediaItemPropertyTitle] as? String,
      song.title, "System media must be ready before the Home gesture")
    player.setAppInBackground(true)
    let artworkDeadline = clock.now.advanced(by: .seconds(6))
    while MPNowPlayingInfoCenter.default().nowPlayingInfo?[MPMediaItemPropertyArtwork] == nil
      && clock.now < artworkDeadline
    {
      try await Task.sleep(for: .milliseconds(100))
    }
    let info = MPNowPlayingInfoCenter.default().nowPlayingInfo
    XCTAssertEqual(info?[MPMediaItemPropertyTitle] as? String, song.title)
    let artwork = info?[MPMediaItemPropertyArtwork] as? MPMediaItemArtwork
    XCTAssertNotNil(artwork, "Native background media must receive the catalogue cover")
    XCTAssertNotNil(artwork?.image(at: CGSize(width: 96, height: 96)))
    player.pause()
    XCTAssertEqual(
      (MPNowPlayingInfoCenter.default().nowPlayingInfo?[MPNowPlayingInfoPropertyPlaybackRate]
        as? NSNumber)?.doubleValue,
      0)
    player.setAppInBackground(false)
    XCTAssertEqual(MPNowPlayingInfoCenter.default().nowPlayingInfo?[MPMediaItemPropertyTitle] as? String, song.title)
  }

  @MainActor
  func testPreviewHandsOffToFullAudioWithoutStopping() async throws {
    let cache = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
      .appendingPathComponent("Audio")
    try? FileManager.default.removeItem(at: cache)
    let results = try await MusicRepository.shared.search("Daft Punk One More Time", filter: .songs)
    guard case .song(let song) = results.first else { return XCTFail("No song to play") }
    let player = PlayerModel()
    player.resetSound()
    player.pitch = 1
    defer {
      player.stop()
      player.resetSound()
    }
    player.play(song, context: [song])
    let clock = ContinuousClock()
    let previewDeadline = clock.now.advanced(by: .seconds(8))
    while player.position <= 0.05 && clock.now < previewDeadline {
      try await Task.sleep(for: .milliseconds(100))
    }
    XCTAssertGreaterThan(player.position, 0.05, "preview did not start")
    XCTAssertTrue(
      player.playbackDiagnostics.hasPrefix("engine"),
      "The startup preview must use the same pitch chain as the full recording")
    XCTAssertEqual(player.appliedPitchCents, 100, accuracy: 0.1)
    player.seek(62)
    XCTAssertEqual(player.position, 62, accuracy: 0.03)
    let deadline = clock.now.advanced(by: .seconds(60))
    while player.isPreparingFullNetworkAudio && clock.now < deadline {
      try await Task.sleep(for: .milliseconds(200))
    }
    XCTAssertFalse(player.isPreparingFullNetworkAudio, "full SABR audio never became ready")
    XCTAssertEqual(player.pitch, 1, "The handoff must preserve the saved semitone setting")
    XCTAssertEqual(player.appliedPitchCents, 100, accuracy: 0.1)
    XCTAssertEqual(player.current?.videoId, song.videoId)
    XCTAssertEqual(player.loadState, .ready)
    XCTAssertGreaterThanOrEqual(
      player.position, 62, "A seek during startup must survive the file handoff")
    XCTAssertGreaterThan(player.duration, 180, "full track was truncated to \(player.duration)s")
    XCTAssertTrue(
      player.playbackDiagnostics.hasPrefix("engine"),
      "completed network audio did not transfer into the effects engine: \(player.playbackDiagnostics)"
    )
    player.pitch = 3
    player.effects = ["bass"]
    XCTAssertEqual(player.appliedPitchCents, 300, accuracy: 0.1)
    XCTAssertTrue(player.appliedAndroidEffects.contains("bass"))
    let before = player.position
    try await Task.sleep(for: .milliseconds(700))
    XCTAssertGreaterThan(player.position, before + 0.2, "playback stopped during SABR handoff")
  }

  @MainActor
  func testNetworkPlaybackContinuesPastTwentySeconds() async throws {
    let cache = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
      .appendingPathComponent("Audio")
    try? FileManager.default.removeItem(at: cache)
    let results = try await MusicRepository.shared.search(
      "The Weeknd Blinding Lights", filter: .songs)
    guard case .song(let song) = results.first else { return XCTFail("No network song") }
    let player = PlayerModel()
    defer { player.stop() }
    player.play(song, context: [song])
    let deadline = ContinuousClock.now.advanced(by: .seconds(32))
    while player.position < 21, ContinuousClock.now < deadline {
      try await Task.sleep(for: .milliseconds(200))
    }
    XCTAssertGreaterThan(
      player.position, 20,
      "network playback stopped at the former preview boundary: \(player.playbackDiagnostics)")
    XCTAssertTrue(player.isPlaying)
  }
}
