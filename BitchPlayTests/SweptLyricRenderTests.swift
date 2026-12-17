import AVFoundation
import BitchPlayAudioCore
import SwiftUI
import UIKit
import XCTest

@testable import BitchPlay

@MainActor
final class SweptLyricRenderTests: XCTestCase {
  func testTabletRendererLeavesAnUpcomingWordDimDuringASilentInterval() throws {
    let text = TabletLyricText("WWWW    HHHH", words: [
      .init(start: 1, end: 2, text: "WWWW"),
      .init(start: 3, end: 4, text: "HHHH"),
    ])
    let waiting = try tabletRendererColumns(text, at: 0.9)
    let resting = try tabletRendererColumns(text, at: 2.5)
    let resumed = try tabletRendererColumns(text, at: 3.6)
    let finished = try tabletRendererColumns(text, at: 4.1)
    XCTAssertGreaterThan(resting.prefix(155).reduce(0, +), waiting.prefix(155).reduce(0, +) * 2)
    XCTAssertEqual(resting.dropFirst(210), waiting.dropFirst(210))
    XCTAssertGreaterThan(resumed.dropFirst(210).reduce(0, +), resting.dropFirst(210).reduce(0, +))
    XCTAssertEqual(resting.prefix(155), finished.prefix(155))
  }

  func testTabletRendererCarriesTheGradientAcrossContiguousSyllables() throws {
    let text = TabletLyricText("WWWW HHHH", words: [
      .init(start: 1, end: 2, text: "WWWW"),
      .init(start: 2, end: 3, text: "HHHH"),
    ])
    let before = try tabletRendererColumns(text, at: 1.995)
    let after = try tabletRendererColumns(text, at: 2.005)
    let later = try tabletRendererColumns(text, at: 2.4)
    let boundaryChange = zip(before, after).reduce(0) { $0 + abs($1.0 - $1.1) }
    let sungChange = zip(after, later).reduce(0) { $0 + abs($1.0 - $1.1) }
    XCTAssertGreaterThan(sungChange, 0)
    XCTAssertLessThan(boundaryChange, sungChange / 6)
  }

  func testTabletRendererGlowsAroundTheHeldSyllableOnly() throws {
    let word = LyricWord(start: 1, end: 3.6, text: "WWWWMMMM", syllables: [
      .init(start: 1, end: 1.4, startCharacter: 0, endCharacter: 4),
      .init(start: 1.4, end: 3.6, startCharacter: 4, endCharacter: 8),
    ])
    let text = TabletLyricText(word.text, words: [word])
    let plain = try tabletRendererColumns(text, at: 2.8)
    let halo = try tabletRendererColumns(text, at: 2.8, glowRadius: 4)
    let difference = zip(plain, halo).map { $1 - $0 }
    XCTAssertEqual(difference.prefix(85).reduce(0, +), 0)
    XCTAssertGreaterThan(difference.dropFirst(165).reduce(0, +), 250)
  }

  func testTabletRendererSweepsRightToLeftWithoutReversingTheLyrics() throws {
    let word = "אבגד"
    let text = TabletLyricText(word, words: [.init(start: 1, end: 3, text: word)])
    let partial = try tabletRendererColumns(text, at: 1.9, direction: .rightToLeft)
    let full = try tabletRendererColumns(text, at: 3, direction: .rightToLeft)
    let left = try XCTUnwrap(full.firstIndex { $0 > 300 })
    let right = try XCTUnwrap(full.lastIndex { $0 > 300 })
    let middle = (left + right) / 2
    let revealedLeft = Double(partial[left..<middle].reduce(0, +)) / Double(full[left..<middle].reduce(0, +))
    let revealedRight = Double(partial[middle...right].reduce(0, +)) / Double(full[middle...right].reduce(0, +))
    XCTAssertGreaterThan(revealedRight, revealedLeft + 0.20)
  }

  func testTabletHaloHugsTheContoursOfTheHeldWordInBlindingLights() throws {
    let word = LyricWord(start: 35.729, end: 37.394, text: "maybe", syllables: [
      .init(start: 35.729, end: 36.489, startCharacter: 0, endCharacter: 3),
      .init(start: 36.489, end: 37.394, startCharacter: 3, endCharacter: 5),
    ])
    let lyric = TabletLyricText(word.text, words: [word])
    let bare = try tabletRendererPixels(lyric, at: 37.41, glowRadius: 0)
    let glow = try tabletRendererPixels(lyric, at: 37.41, glowRadius: 3.7)
    var closestChange = 0
    var distantChange = 0
    for y in 11..<(bare.height - 11) {
      for x in 11..<180 where bare.red[y * bare.width + x] == 0 {
        let pixel = y * bare.width + x
        let change = Int(glow.red[pixel])
        guard change > 0 else { continue }
        var distance = 144
        for dy in -11...11 {
          for dx in -11...11 where dx * dx + dy * dy < distance {
            if bare.red[(y + dy) * bare.width + x + dx] > 170 { distance = dx * dx + dy * dy }
          }
        }
        if distance <= 16 { closestChange = max(closestChange, change) }
        if distance >= 81 { distantChange = max(distantChange, change) }
      }
    }
    XCTAssertGreaterThan(closestChange, 13)
    XCTAssertLessThanOrEqual(distantChange, 2)
  }

  func testTabletSustainedLettersDoNotMoveAsOneBlock() throws {
    let cue = LyricWord(start: 2, end: 4.26, text: "ooo")
    let lyric = TabletLyricText(cue.text, words: [cue])
    let still = try tabletRendererPixels(lyric, at: 2.95, glowRadius: 0)
    let rising = try tabletRendererPixels(lyric, at: 2.95, glowRadius: 0, motion: true)
    func top(_ pixels: [UInt8], _ columns: Range<Int>) throws -> Int {
      try XCTUnwrap((0..<still.height).first { y in
        columns.contains { x in pixels[y * still.width + x] > 45 }
      })
    }
    let first = try top(still.red, 4..<20) - top(rising.red, 4..<20)
    let last = try top(still.red, 56..<72) - top(rising.red, 56..<72)
    XCTAssertGreaterThan(first, last)
    let resting = try tabletRendererPixels(lyric, at: 6, glowRadius: 0, motion: true)
    let original = try tabletRendererPixels(lyric, at: 6, glowRadius: 0)
    XCTAssertEqual(resting.red, original.red)
  }

  func testTabletOutgoingHaloLeavesNoLightAfterHandoff() throws {
    let word = LyricWord(start: 58.916, end: 60.964, text: "gone")
    let lyric = TabletLyricText(word.text, words: [word])
    let position = word.end + 0.012
    let background = try tabletRendererPixels(lyric, at: position, glowRadius: 0, emphasis: 0)
    let fading = try tabletRendererPixels(lyric, at: position, glowRadius: 4, emphasis: 0, haloEmphasis: 0.25)
    let finished = try tabletRendererPixels(lyric, at: word.end + 0.033, glowRadius: 4, emphasis: 0)
    XCTAssertGreaterThan(zip(fading.red, background.red).map { Int($0) - Int($1) }.max() ?? 0, 3)
    XCTAssertEqual(finished.red, background.red)
  }

  func testTabletSustainedLightLeavesTheWordWithoutLightingTheNextOne() throws {
    let source = TabletLyricText("ooh, I'm", words: [
      .init(start: 61.79, end: 64.047, text: "ooh,"),
      .init(start: 64.047, end: 64.588, text: "I'm")
    ])
    var light = [Int]()
    for frame in -135...60 {
      let position = 64.047 + Double(frame) / 60
      let bare = try tabletRendererPixels(source, at: position, glowRadius: 5, haloEmphasis: 0, motion: true, fullSize: true)
      let lit = try tabletRendererPixels(source, at: position, glowRadius: 5, motion: true, fullSize: true)
      var total = 0
      var spill = 0
      for index in bare.red.indices where bare.red[index] < 5 {
        let delta = max(0, Int(lit.red[index]) - Int(bare.red[index]))
        if index % bare.width < 190 { total += delta }
        if index % bare.width > 240 { spill = max(spill, delta) }
      }
      light.append(total)
      XCTAssertLessThanOrEqual(spill, 1)
    }
    let peak = try XCTUnwrap(light.max())
    XCTAssertGreaterThan(peak, 0)
    XCTAssertLessThan(light[5], peak / 10)
    XCTAssertGreaterThan(light[125], peak / 2)
    XCTAssertLessThan(light[180], peak / 5)
    XCTAssertEqual(light.last, 0)
  }

  private func tabletRendererColumns(_ text: TabletLyricText, at position: Double,
    glowRadius: Double = 0, direction: LayoutDirection = .leftToRight) throws -> [Int] {
    let raster = try tabletRendererPixels(text, at: position, glowRadius: glowRadius, direction: direction)
    return (0..<raster.width).map { x in
      (0..<raster.height).reduce(0) { $0 + Int(raster.red[$1 * raster.width + x]) }
    }
  }

  private func tabletRendererPixels(_ text: TabletLyricText, at position: Double,
    glowRadius: Double, direction: LayoutDirection = .leftToRight, emphasis: Double = 1, haloEmphasis: Double? = nil, motion: Bool = false, fullSize: Bool = false)
    throws -> (width: Int, height: Int, red: [UInt8]) {
    let render = ImageRenderer(content: text.text
      .font(.system(size: fullSize ? 48 : 42, weight: .bold)).foregroundStyle(.white)
      .textRenderer(TabletLyricWordRenderer(words: text.words, position: position,
        feather: fullSize ? 24.48 : 21, idleOpacity: fullSize ? 0.38 : 0.28, emphasis: emphasis, haloEmphasis: haloEmphasis ?? emphasis, glowRadius: glowRadius,
        liftsSyllables: motion, glowSpans: text.glowSpans))
      .frame(width: fullSize ? 200 : 380, height: 100, alignment: .leading).background(.black)
      .environment(\.layoutDirection, direction))
    render.scale = fullSize ? 2 : 1
    let image = try XCTUnwrap(render.cgImage)
    var bytes = [UInt8](repeating: 0, count: image.width * image.height * 4)
    try bytes.withUnsafeMutableBytes { buffer in
      let context = try XCTUnwrap(CGContext(data: buffer.baseAddress, width: image.width,
        height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4,
        space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
      context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
    }
    return (image.width, image.height, stride(from: 0, to: bytes.count, by: 4).map { bytes[$0] })
  }

  func testResumeAfterPausedSeekNeverRestoresThePreviousWordFrame() async throws {
    let player = PlayerModel(scrobblePreferences: nil, hapticsPreferences: nil, soundPreferences: nil)
    let app = AppModel(stateURL: FileManager.default.temporaryDirectory
      .appendingPathComponent("lyric-resume-\(UUID().uuidString).json"), scrobblePreferences: nil)
    app.settings.lyricsOffsetMs = 0
    player.duration = 30
    player.position = 2
    player.isPlaying = true
    let clock = LyricFrameClock()
    clock.publish(.init(date: .now, position: 2, playbackRevision: player.presentationRevision))
    var phrasePositions: [Double] = []
    let root = VStack {
      TimedLyricWords(identity: UUID(), text: "first later",
        words: [.init(start: 1, end: 4, text: "first"), .init(start: 18, end: 24, text: "later")],
        fontSize: 48, alignEnd: false, rise: false, glow: false, active: true)
      LyricPositionProbe { phrasePositions.append($0) }
    }
      .environment(\.lyricFrameClock, clock).environment(\.scenePhase, .active)
      .environment(player).environment(app).frame(width: 500)
    let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene)
    let oldKey = scene.windows.first(where: \.isKeyWindow)
    let window = UIWindow(windowScene: scene)
    let host = UIHostingController(rootView: root)
    window.rootViewController = host
    window.makeKeyAndVisible()
    defer { player.stop(); window.isHidden = true; oldKey?.makeKey() }
    func sweep(in view: UIView) -> SweptLyricUIView? {
      (view as? SweptLyricUIView) ?? view.subviews.lazy.compactMap(sweep(in:)).first
    }
    let deadline = ContinuousClock.now.advanced(by: .seconds(2))
    while sweep(in: host.view) == nil, ContinuousClock.now < deadline {
      host.view.setNeedsLayout()
      host.view.layoutIfNeeded()
      try await Task.sleep(for: .milliseconds(10))
    }
    let rendered = try XCTUnwrap(sweep(in: host.view))
    XCTAssertEqual(rendered.position, 2, accuracy: 0.001)
    XCTAssertEqual(try XCTUnwrap(phrasePositions.last), 2, accuracy: 0.001)
    player.isPlaying = false
    player.position = 20
    try await Task.sleep(for: .milliseconds(50))
    XCTAssertEqual(rendered.position, 20, accuracy: 0.001)
    XCTAssertEqual(try XCTUnwrap(phrasePositions.last), 20, accuracy: 0.001)
    player.isPlaying = true
    try await Task.sleep(for: .milliseconds(50))
    XCTAssertEqual(rendered.position, 20, accuracy: 0.001)
    XCTAssertEqual(try XCTUnwrap(phrasePositions.last), 20, accuracy: 0.001)
    XCTAssertFalse(clock.matches(player))
    clock.publish(.init(date: .now, position: 20.1, playbackRevision: player.presentationRevision))
    try await Task.sleep(for: .milliseconds(50))
    XCTAssertTrue(clock.matches(player))
    XCTAssertEqual(rendered.position, 20.1, accuracy: 0.001)
    XCTAssertEqual(try XCTUnwrap(phrasePositions.last), 20.1, accuracy: 0.001)
  }

  func testTabletUpcomingPlainPhraseContrastMatchesTheNativeReference() throws {
    guard UIDevice.current.userInterfaceIdiom == .pad else { throw XCTSkip("iPad contrast") }
    let player = PlayerModel(scrobblePreferences: nil, hapticsPreferences: nil, soundPreferences: nil)
    let app = AppModel()
    app.settings.syncedLyrics = true
    app.settings.reduceAnimation = true
    let line = LyricLine(time: 1, text: "He pulls her in with a drink and a smile")
    func peak(size: CGFloat, active: Bool, sung: Bool) throws -> Double {
      let renderer = ImageRenderer(content: TimedLyricText(line: line, fontSize: size,
        active: active, sung: sung)
        .environment(player).environment(app)
        .foregroundStyle(.white).opacity(active ? 1 : 0.8)
        .frame(width: 588).background(.black))
      renderer.scale = 1
      let image = try XCTUnwrap(renderer.cgImage)
      var bytes = [UInt8](repeating: 0, count: image.width * image.height * 4)
      try bytes.withUnsafeMutableBytes { data in
        let context = try XCTUnwrap(CGContext(data: data.baseAddress, width: image.width,
          height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4,
          space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
      }
      return stride(from: 0, to: bytes.count, by: 4).map { Double(bytes[$0]) }.max() ?? 0
    }
    let white = try peak(size: 48, active: true, sung: false)
    XCTAssertGreaterThan(white, 200)
    XCTAssertEqual(try peak(size: 48, active: false, sung: false) / white, 0.16, accuracy: 0.02)
    XCTAssertEqual(try peak(size: 48, active: false, sung: true) / white, 0.12, accuracy: 0.02)
    XCTAssertEqual(try peak(size: 34, active: false, sung: false) / white, 0.12, accuracy: 0.02)
  }

  func testTabletCompactPhraseParagraphsMatchNativeH4untHeights() throws {
    guard UIDevice.current.userInterfaceIdiom == .pad else { throw XCTSkip("iPad geometry") }
    let player = PlayerModel()
    let app = AppModel()
    for (text, nativeHeight): (String, CGFloat) in [
      ("We are gonna haunt you (haunt you, oh-oh)", 114.6),
      ("O-o-oh no, who's there? You keep gettin' me scared (oh-oh, oh-oh)", 171.8)
    ] {
      let line = LyricLine(time: 1, text: text)
      let host = UIHostingController(rootView: TimedLyricText(line: line, fontSize: 48)
        .environment(player).environment(app).frame(width: 588))
      let size = host.sizeThatFits(in: CGSize(width: 588, height: 1000))
      print("TABLET_NATIVE_COMPACT_PARAGRAPH height=\(size.height)")
      XCTAssertEqual(size.height - 40, nativeHeight, accuracy: 1)
    }
  }

  func testTabletWordParagraphMatchesNativeTwoLinePitch() throws {
    guard UIDevice.current.userInterfaceIdiom == .pad else { throw XCTSkip("iPad geometry") }
    let text = "I can't see clearly when you're gone"
    let line = LyricLine(time: 1, text: text, words: [.init(start: 1, end: 4, text: text)])
    let player = PlayerModel()
    let app = AppModel()
    let host = UIHostingController(rootView: TimedLyricText(line: line, fontSize: 48)
      .environment(player).environment(app).frame(width: 588))
    let size = host.sizeThatFits(in: CGSize(width: 588, height: 1000))
    print("TABLET_NATIVE_PARAGRAPH height=\(size.height)")
    XCTAssertEqual(size.height, 176, accuracy: 3)
  }

  func testHostedLyricSweepFollowsLocalPlaybackAndPausedSeek() async throws {
    let state = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let documents = try XCTUnwrap(FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first)
    let audio = documents.appendingPathComponent(UUID().uuidString + ".caf")
    let player = PlayerModel(scrobblePreferences: nil, hapticsPreferences: nil, soundPreferences: nil)
    let app = AppModel(stateURL: state, scrobblePreferences: nil, sessionIsSignedIn: { false })
    defer {
      player.stop()
      try? FileManager.default.removeItem(at: audio)
      try? FileManager.default.removeItem(at: state)
    }
    let format = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 2))
    let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 44100 * 8))
    buffer.frameLength = buffer.frameCapacity
    for channel in 0..<2 {
      let samples = try XCTUnwrap(buffer.floatChannelData?[channel])
      for frame in 0..<Int(buffer.frameLength) { samples[frame] = 0 }
    }
    try AVAudioFile(forWriting: audio, settings: format.settings).write(from: buffer)
    app.settings.lyricsOffsetMs = 0
    let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene)
    let oldKey = scene.windows.first(where: \.isKeyWindow)
    let root = TimedLyricWords(identity: UUID(), text: "rapid words",
      words: [.init(start: 0.4, end: 0.5, text: "rapid"), .init(start: 0.5, end: 0.65, text: "words")],
      fontSize: 34, alignEnd: false, rise: false, glow: false, active: true)
      .lyricFrameClock(playing: true)
      .environment(\.scenePhase, .active).environment(player).environment(app)
    let host = UIHostingController(rootView: root)
    let window = UIWindow(windowScene: scene)
    window.rootViewController = host
    window.makeKeyAndVisible()
    defer { window.isHidden = true; oldKey?.makeKey() }
    func sweep(in view: UIView) -> SweptLyricUIView? {
      (view as? SweptLyricUIView) ?? view.subviews.lazy.compactMap(sweep(in:)).first
    }
    let song = Song(videoId: "offline-word-sweep", title: "Rapid words", artist: "Test",
      durationText: "0:08", localFile: audio.lastPathComponent)
    player.play(song, context: [song])
    let deadline = ContinuousClock.now.advanced(by: .seconds(4))
    while (sweep(in: host.view)?.position ?? 0) < 0.55, ContinuousClock.now < deadline {
      try await Task.sleep(for: .milliseconds(10))
    }
    let rendered = try XCTUnwrap(sweep(in: host.view))
    XCTAssertGreaterThanOrEqual(rendered.position, 0.55)
    player.pause()
    player.seek(0.425)
    try await Task.sleep(for: .milliseconds(150))
    XCTAssertFalse(player.isPlaying)
    XCTAssertEqual(rendered.position, 0.425, accuracy: 0.003)
    try await Task.sleep(for: .milliseconds(100))
    XCTAssertEqual(rendered.position, 0.425, accuracy: 0.003)
  }

  func testNativeSweepTracksRapidWordsWithoutSchedulingHiddenHaloFrames() {
    let clock = LyricFrameClock()
    let identity = UUID()
    let words = [
      LyricWord(start: 1.00, end: 1.05, text: "one"),
      LyricWord(start: 1.05, end: 1.10, text: "two"),
      LyricWord(start: 1.10, end: 1.15, text: "three"),
    ]
    let window = AppleHeldLyricMotion.window(words: words)
    let text = SweptLyricUIView()
    let halo = SweptLyricUIView()
    let sampler = LyricFrameSampler()
    halo.renderPass = .glow
    for view in [text, halo] {
      view.configure(identity: identity, text: "one two three", words: words, size: 34,
        alignEnd: false, sampler: sampler)
      view.setSweepClock(clock, position: 0, window: window, lyricsOffset: 0.08)
    }
    let initialPosition = text.position
    var sampled: [Double] = []
    for frame in 0...18 {
      let position = 1.08 + Double(frame) / 120
      clock.publish(.init(date: Date(timeIntervalSinceReferenceDate: position), position: position))
      sampled.append(text.position)
      XCTAssertEqual(text.position, position - 0.08, accuracy: 0.000001)
      XCTAssertEqual(halo.position, initialPosition)
    }
    XCTAssertEqual(Set(sampled).count, 19)

    let held = [LyricWord(start: 2, end: 5, text: "oh")]
    let heldWindow = AppleHeldLyricMotion.window(words: held)
    let heldIdentity = UUID()
    for view in [text, halo] {
      view.configure(identity: heldIdentity, text: "oh", words: held, size: 34,
        alignEnd: false, sampler: sampler)
      view.setSweepClock(clock, position: 0, window: heldWindow, lyricsOffset: 0)
    }
    clock.publish(.init(date: .now, position: 3))
    XCTAssertEqual(text.position, 3)
    XCTAssertEqual(halo.position, 3)
    clock.publish(.init(date: .now, position: 8))
    XCTAssertEqual(text.position, heldWindow.upperBound + 0.001, accuracy: 0.000001)
    XCTAssertEqual(halo.position, text.position)
    text.stopSweepClock()
    clock.publish(.init(date: .now, position: 2.5))
    XCTAssertEqual(halo.position, 2.5)
    XCTAssertEqual(text.position, heldWindow.upperBound + 0.001, accuracy: 0.000001)
  }

  func testVisibleLyricLayersReceiveTheSameDisplayFrame() async throws {
    let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene)
    let oldKey = scene.windows.first(where: \.isKeyWindow)
    var lead: [Date] = []
    var backing: [Date] = []
    let player = PlayerModel(scrobblePreferences: nil, hapticsPreferences: nil, soundPreferences: nil)
    defer { player.stop() }
    let root = VStack {
      LyricFrameProbe { lead.append($0) }
      LyricFrameProbe { backing.append($0) }
    }
    .lyricFrameClock(playing: true)
    .environment(\.scenePhase, .active)
    .environment(player)
    let window = UIWindow(windowScene: scene)
    window.rootViewController = UIHostingController(rootView: root)
    window.makeKeyAndVisible()
    defer { window.isHidden = true; oldKey?.makeKey() }
    let deadline = ContinuousClock.now.advanced(by: .seconds(3))
    while min(lead.count, backing.count) < 8, ContinuousClock.now < deadline {
      try await Task.sleep(for: .milliseconds(20))
    }
    XCTAssertGreaterThanOrEqual(min(lead.count, backing.count), 8)
    XCTAssertEqual(Array(lead.suffix(8)), Array(backing.suffix(8)))
    XCTAssertEqual(Set(lead.suffix(8)).count, 8)
  }

  func testDynastyHeldWordPaintsItsHaloAtTheActualDeviceWidth() throws {
    try auditDynastyHalo(line: LyricLine(time: 106, text: "Tumbled like it was stone", words: [
      .init(start: 106, end: 106.5, text: "Tumbled"), .init(start: 106.5, end: 107, text: "like"),
      .init(start: 107, end: 107.5, text: "it"), .init(start: 107.5, end: 108.258, text: "was"),
      .init(start: 108.258, end: 113.725, text: "stone")]), position: 111, name: "stone")
  }

  func testDynastyMillionRetainsItsHaloWhenUnfocusedBlurIsDisabled() throws {
    try auditDynastyHalo(line: LyricLine(time: 21.917,
      text: "Made it through the maze to find my one in a million", words: [
      .init(start: 21.917, end: 22.643, text: "Made"),
      .init(start: 22.643, end: 22.821, text: "it"),
      .init(start: 22.821, end: 23.101, text: "through"),
      .init(start: 23.101, end: 23.357, text: "the"),
      .init(start: 23.357, end: 23.934, text: "maze"),
      .init(start: 23.934, end: 24.148, text: "to"),
      .init(start: 24.148, end: 24.612, text: "find"),
      .init(start: 24.612, end: 25.118, text: "my"),
      .init(start: 25.118, end: 25.397, text: "one"),
      .init(start: 25.397, end: 25.647, text: "in"),
      .init(start: 25.647, end: 26.111, text: "a"),
      .init(start: 26.111, end: 28.49, text: "million")]), position: 27.2, name: "million")
  }

  private func auditDynastyHalo(line: BitchPlay.LyricLine, position: Double, name: String) throws {
    let state = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let app = AppModel(stateURL: state, scrobblePreferences: nil, sessionIsSignedIn: { false })
    let player = PlayerModel(scrobblePreferences: nil, hapticsPreferences: nil, soundPreferences: nil)
    defer { player.stop(); try? FileManager.default.removeItem(at: state) }
    app.settings.syncedLyrics = true
    app.settings.reduceAnimation = false
    app.settings.lyricsBlur = true
    app.settings.reduceBlur = false
    player.position = position
    let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene)
    let width = scene.screen.bounds.width
    let oldKey = scene.windows.first(where: \.isKeyWindow)
    let root = TimedLyricText(line: line, fontSize: 34, focused: true)
      .foregroundStyle(.white).padding(.horizontal, 22).padding(.top, 50)
      .frame(width: width, height: 320, alignment: .topLeading).background(.black)
      .environment(app).environment(player).ignoresSafeArea()
    let host = UIHostingController(rootView: root)
    let window = UIWindow(windowScene: scene)
    window.frame = CGRect(x: 0, y: 0, width: width, height: 320)
    window.overrideUserInterfaceStyle = .dark
    window.rootViewController = host
    window.makeKeyAndVisible()
    defer { window.isHidden = true; oldKey?.makeKey() }
    func snapshot() -> UIImage {
      host.view.frame = window.bounds
      host.view.layoutIfNeeded()
      RunLoop.current.run(until: Date().addingTimeInterval(0.6))
      let format = UIGraphicsImageRendererFormat()
      format.scale = scene.screen.scale
      return UIGraphicsImageRenderer(size: window.bounds.size, format: format).image { _ in
        window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
      }
    }
    func glowCanvases(in view: UIView) -> [SweptLyricUIView] {
      let current = (view as? SweptLyricUIView).flatMap { $0.renderPass == .glow ? $0 : nil }
      return (current.map { [$0] } ?? []) + view.subviews.flatMap { glowCanvases(in: $0) }
    }
    func rgb(_ image: UIImage) throws -> [UInt8] {
      let cg = try XCTUnwrap(image.cgImage)
      var bytes = [UInt8](repeating: 0, count: cg.width * cg.height * 4)
      bytes.withUnsafeMutableBytes { buffer in
        let context = CGContext(data: buffer.baseAddress, width: cg.width, height: cg.height,
          bitsPerComponent: 8, bytesPerRow: cg.width * 4, space: CGColorSpaceCreateDeviceRGB(),
          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.draw(cg, in: CGRect(x: 0, y: 0, width: cg.width, height: cg.height))
      }
      return bytes
    }
    let enabled = snapshot()
    let canvases = glowCanvases(in: host.view)
    XCTAssertFalse(canvases.isEmpty)
    canvases.forEach { $0.isHidden = true }
    let disabled = snapshot()
    canvases.forEach { $0.isHidden = false }
    app.settings.lyricsBlur = false
    let crisp = snapshot()
    app.settings.reduceBlur = true
    let reducedBlur = snapshot()
    let off = try rgb(disabled)
    for (label, image) in [("default", enabled), ("crisp unfocused lines", crisp),
      ("reduced dynamic blur", reducedBlur)] {
      let on = try rgb(image)
      let count = stride(from: 0, to: min(off.count, on.count), by: 4).filter {
        max(off[$0], off[$0 + 1], off[$0 + 2]) < 3 && max(on[$0], on[$0 + 1], on[$0 + 2]) > 6
      }.count
      print("DYNASTY_HALO word=\(name) width=\(width) setting=\(label) outsideInkPixels=\(count)")
      XCTAssertGreaterThan(count, 50,
        "The active held-word halo must remain visible with \(label) at this device width")
      let attachment = XCTAttachment(image: image)
      attachment.name = "Dynasty \(name) \(label) width \(Int(width))"
      attachment.lifetime = .keepAlways
      add(attachment)
    }
    let control = XCTAttachment(image: disabled)
    control.name = "Dynasty \(name) halo hidden control"
    control.lifetime = .keepAlways
    add(control)
  }

  func testFocusedPhraseWaitsInCrispGrayUntilTheActualFirstWord() throws {
    let player = PlayerModel()
    let app = AppModel()
    let saved = app.settings
    defer { app.settings = saved }
    app.settings.syncedLyrics = true
    app.settings.reduceAnimation = true
    let line = LyricLine(time: 1, text: "The crowd",
      words: [.init(start: 1, end: 1.4, text: "The"),
              .init(start: 1.4, end: 2.1, text: "crowd")])
    let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene)
    let previousKey = scene.windows.first(where: \.isKeyWindow)
    let window = UIWindow(windowScene: scene)
    window.frame = CGRect(x: 0, y: 0, width: 390, height: 100)
    defer {
      window.isHidden = true
      previousKey?.makeKey()
    }
    func pixels(position: Double, active: Bool, focused: Bool) throws -> [UInt8] {
      player.position = position
      let host = UIHostingController(rootView:
        TimedLyricText(line: line, fontSize: 34, active: active, focused: focused)
          .environment(player).environment(app)
          .frame(width: 390, height: 100, alignment: .topLeading)
          .background(.black).ignoresSafeArea())
      window.rootViewController = host
      window.makeKeyAndVisible()
      host.view.frame = window.bounds
      host.view.layoutIfNeeded()
      RunLoop.current.run(until: Date().addingTimeInterval(0.1))
      let format = UIGraphicsImageRendererFormat()
      format.scale = 1
      let image = UIGraphicsImageRenderer(size: window.bounds.size, format: format).image { _ in
        window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
      }
      let cg = try XCTUnwrap(image.cgImage)
      var bytes = [UInt8](repeating: 0, count: cg.width * cg.height * 4)
      bytes.withUnsafeMutableBytes { buffer in
        let context = CGContext(data: buffer.baseAddress, width: cg.width, height: cg.height,
          bitsPerComponent: 8, bytesPerRow: cg.width * 4,
          space: CGColorSpaceCreateDeviceRGB(),
          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.draw(cg, in: CGRect(x: 0, y: 0, width: cg.width, height: cg.height))
      }
      return stride(from: 0, to: bytes.count, by: 4).map { bytes[$0] }
    }
    let waiting = try pixels(position: 0.3, active: false, focused: true)
    let laterInRest = try pixels(position: 0.8, active: false, focused: true)
    let firstVocalNotYetSung = try pixels(position: 0.8, active: true, focused: true)
    let singing = try pixels(position: 1.3, active: true, focused: true)
    let firstWordBeforeActivityRefresh = try pixels(position: 1.3, active: false, focused: true)
    let distant = try pixels(position: 0.3, active: false, focused: false)
    let outgoingRelease = try pixels(position: 1.9, active: true, focused: false)
    XCTAssertGreaterThan(waiting.max() ?? 0, 100, "The waiting phrase must already be legible gray")
    XCTAssertLessThan(waiting.max() ?? 255, 140, "Focus alone must never whiten a word")
    XCTAssertEqual(waiting, laterInRest, "A rest must not slowly fill or dim the waiting phrase")
    XCTAssertEqual(waiting, firstVocalNotYetSung,
      "Waiting focus must use the same crisp unsung ink as the current phrase")
    XCTAssertGreaterThan(singing.max() ?? 0, 240, "White must enter on the real word clock")
    XCTAssertEqual(firstWordBeforeActivityRefresh, singing,
      "A focused lead must follow its word clock without waiting for another activity update")
    XCTAssertLessThan(distant.max() ?? 255, 60)
    XCTAssertLessThan(outgoingRelease.max() ?? 255, 60,
      "An outgoing provider release must not keep a second lead white after focus has moved")
  }

  func testInstrumentalDepartureKeepsTheIncomingPhraseInTheSameLayoutSlot() {
    let player = PlayerModel()
    let app = AppModel()
    let line = LyricLine(time: 14.2, text: "I'm having the thoughts all again")
    func height(gapActive: Bool) -> CGFloat {
      let host = UIHostingController(
        rootView: VStack(alignment: .leading, spacing: 0) {
          InstrumentalLyricDots(start: 0, end: 14.2, active: gapActive)
          TimedLyricText(line: line, fontSize: 34, active: !gapActive)
        }.environment(player).environment(app).frame(width: 346))
      return host.sizeThatFits(in: CGSize(width: 346, height: 1000)).height
    }
    XCTAssertEqual(height(gapActive: true), height(gapActive: false), accuracy: 0.5,
      "The dot exit must not move the following phrase before its animated scroll")
  }

  func testBackingVocalDoesNotResizeTheRowDuringFocusHandover() {
    let player = PlayerModel()
    player.position = 58
    let app = AppModel()
    let saved = app.settings
    defer { app.settings = saved }
    app.settings.syncedLyrics = true
    let lead = "We could've had it all"
    let backing = "You're gonna wish you never had met me"
    let line = LyricLine(
      time: 58.906, text: lead,
      words: [.init(start: 58.906, end: 63.252, text: lead)],
      background: .init(time: 60, text: backing, words: [.init(start: 60, end: 64, text: backing)]))
    func height(active: Bool, sung: Bool) -> CGFloat {
      let host = UIHostingController(
        rootView: TimedLyricText(line: line, fontSize: 34, active: active, sung: sung)
          .environment(player).environment(app).frame(width: 346))
      return host.sizeThatFits(in: CGSize(width: 346, height: 1000)).height
    }
    let incoming = height(active: false, sung: false)
    let singing = height(active: true, sung: false)
    let outgoing = height(active: false, sung: true)
    XCTAssertEqual(incoming, singing, accuracy: 0.5,
      "An incoming backing vocal must not change the scroll geometry during the handover")
    XCTAssertEqual(outgoing, singing, accuracy: 0.5)
  }

  func testRecordedLeadAndBackingVocalKeepTheNextPhraseAtItsMeasuredDistance() {
    let player = PlayerModel()
    player.position = 62
    let app = AppModel()
    let saved = app.settings
    defer { app.settings = saved }
    app.settings.syncedLyrics = true
    let lead = "We could've had it all"
    let backing = "You're gonna wish you never had met me"
    let line = LyricLine(
      time: 58.906, text: lead,
      words: [LyricWord(start: 58.906, end: 63.252, text: lead)],
      background: LyricVocal(
        time: 60, text: backing,
        words: [LyricWord(start: 60, end: 64, text: backing)]))
    let host = UIHostingController(
      rootView:
        TimedLyricText(line: line, fontSize: 34).environment(player).environment(app)
        .frame(width: 346))
    let size = host.sizeThatFits(in: CGSize(width: 346, height: 1000))

    XCTAssertEqual(size.height, 176, accuracy: 1)
  }
  func testHostedHeldWordDoesNotClipItsLeftInk() throws {
    let words = [LyricWord(start: 1, end: 4, text: "all")]
    let player = PlayerModel()
    player.position = 2.8
    let app = AppModel()
    let originalSettings = app.settings
    defer { app.settings = originalSettings }
    app.settings.syncedLyrics = true
    app.settings.reduceAnimation = false
    let line = LyricLine(time: 1, text: "all", words: words)
    let root = ScrollView {
      LazyVStack(alignment: .leading, spacing: 0) {
        TimedLyricText(line: line, fontSize: 34)
          .foregroundStyle(.white).blur(radius: 0)
          .frame(maxWidth: .infinity, alignment: .leading)
      }.padding(.horizontal, 20)
    }.contentMargins(.top, 30, for: .scrollContent)
      .mask { Color.white }
      .environment(player).environment(app)
      .frame(width: 390, height: 150, alignment: .topLeading).background(.black)
      .ignoresSafeArea()
    let host = UIHostingController(rootView: root)
    let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene)
    let previousKey = scene.windows.first(where: \.isKeyWindow)
    let window = UIWindow(windowScene: scene)
    window.frame = CGRect(x: 0, y: 0, width: 390, height: 150)
    window.rootViewController = host
    window.makeKeyAndVisible()
    defer {
      window.isHidden = true
      previousKey?.makeKey()
    }
    host.view.frame = window.bounds
    host.view.setNeedsLayout()
    host.view.layoutIfNeeded()
    RunLoop.current.run(until: Date().addingTimeInterval(0.1))
    let format = UIGraphicsImageRendererFormat()
    format.scale = 3
    let image = UIGraphicsImageRenderer(size: window.bounds.size, format: format).image { _ in
      window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
    }
    let attachment = XCTAttachment(image: image)
    attachment.name = "Hosted held word real SwiftUI margin"
    attachment.lifetime = .keepAlways
    add(attachment)
    let cg = try XCTUnwrap(image.cgImage)
    var bytes = [UInt8](repeating: 0, count: cg.width * cg.height * 4)
    bytes.withUnsafeMutableBytes { buffer in
      let context = CGContext(
        data: buffer.baseAddress, width: cg.width, height: cg.height,
        bitsPerComponent: 8, bytesPerRow: cg.width * 4,
        space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
      context.draw(cg, in: CGRect(x: 0, y: 0, width: cg.width, height: cg.height))
    }
    var inkInMargin = 0
    for y in 0..<cg.height {
      for x in 60..<90 where bytes[(y * cg.width + x) * 4] > 128 { inkInMargin += 1 }
    }
    func inspect(_ view: UIView) {
      if let lyric = view as? SweptLyricUIView {
        print(
          "HOSTED_LYRIC frame=\(lyric.frame) bounds=\(lyric.bounds) outset=\(lyric.renderOutset)")
        var parent = lyric.superview
        for _ in 0..<6 {
          guard let view = parent else { break }
          print("HOSTED_PARENT \(type(of: view)) frame=\(view.frame) clips=\(view.clipsToBounds)")
          parent = view.superview
        }
      }
      for child in view.subviews { inspect(child) }
    }
    inspect(window)
    XCTAssertTrue(
      stride(from: 0, to: bytes.count, by: 4).contains { bytes[$0] > 128 },
      "The hosting fixture must render before checking clipping")
    XCTAssertGreaterThan(
      inkInMargin, 0, "The hosted renderer clipped the growing letter at its text origin")
  }
  func testTabletReferencePreservesNativeKerningAndWrapping() throws {
    guard UIDevice.current.userInterfaceIdiom == .pad else { throw XCTSkip("iPad typography") }
    let text = "You don't even have to do too much"
    let font = LyricTypography.font(size: 48)
    let prefix = ("You don't even have to do" as NSString).size(withAttributes: [.font: font]).width
    XCTAssertLessThan(prefix, 568)
    let view = SweptLyricUIView()
    view.configure(identity: UUID(), text: text, words: [.init(start: 0, end: 4, text: text)],
      size: 48, alignEnd: false, renderOutset: 24)
    XCTAssertEqual(view.laidOutLinesForAudit(width: 616), ["You don't even have to do", "too much"])
  }

  func testSystemLyricFontKeepsTheRecordedChorusWrapping() {
    let font = LyricTypography.font(size: 34)
    let first = ("We could've had" as NSString).size(withAttributes: [.font: font]).width
    let whole = ("We could've had it all" as NSString).size(withAttributes: [.font: font]).width

    XCTAssertLessThan(first, 330)
    XCTAssertGreaterThan(whole, 330)
    let view = SweptLyricUIView()
    view.configure(
      identity: UUID(), text: "We could've had it all",
      words: [LyricWord(start: 1, end: 3, text: "We could've had it all")],
      size: 34, alignEnd: false)
    XCTAssertGreaterThan(view.measure(width: 330).height, 70)
    XCTAssertEqual(view.laidOutLinesForAudit(width: 326), ["We could've had", "it all"])
    let referencePhrases: [(String, [String])] = [
      (
        "Reaching a fever pitch, and it's bringing me out the dark",
        ["Reaching a fever", "pitch, and it's", "bringing me out the", "dark"]
      ),
      (
        "Reaching a fever pitch it's bringing me out the dark",
        ["Reaching a fever", "pitch it's bringing", "me out the dark"]
      ),
    ]
    for (text, expected) in referencePhrases {
      let phrase = SweptLyricUIView()
      phrase.configure(identity: UUID(), text: text, words: [], size: 34, alignEnd: false)
      XCTAssertEqual(phrase.laidOutLinesForAudit(width: 326), expected)
    }
    let weights: [UIFont.Weight] = [.regular, .medium, .semibold, .bold, .heavy]
    let format = UIGraphicsImageRendererFormat()
    format.scale = 3
    let atlas = UIGraphicsImageRenderer(size: CGSize(width: 390, height: 1000), format: format)
      .image { context in
        UIColor.black.setFill()
        context.fill(CGRect(x: 0, y: 0, width: 390, height: 1000))
        for index in 0..<10 {
          let size: CGFloat = index < 5 ? 34 : 22
          let text = index < 5 ? "We could've had" : "You're gonna wish you never"
          (text as NSString).draw(
            at: CGPoint(x: 30, y: index * 100 + 20),
            withAttributes: [
              .font: UIFont.systemFont(ofSize: size, weight: weights[index % 5]),
              .foregroundColor: UIColor.white,
            ])
        }
      }
    let attachment = XCTAttachment(image: atlas)
    attachment.name = "Native font weights main and backing"
    attachment.lifetime = .keepAlways
    add(attachment)
  }
  func testHaloCannotLightInkAheadOfTheSweepOrSurviveLosingFocus() throws {
    let view = SweptLyricUIView()
    view.configure(
      identity: UUID(), text: "all",
      words: [LyricWord(start: 1, end: 4, text: "all")], size: 34, alignEnd: false,
      renderOutset: 16)
    view.frame = CGRect(origin: .zero, size: view.measure(width: 180))
    view.dimAlpha = 0
    let format = UIGraphicsImageRendererFormat()
    format.scale = 3
    let renderer = UIGraphicsImageRenderer(size: view.bounds.size, format: format)
    func alpha(_ pass: LyricRenderPass) throws -> [UInt8] {
      view.renderPass = pass
      let image = renderer.image { _ in view.draw(view.bounds) }
      let cg = try XCTUnwrap(image.cgImage)
      var bytes = [UInt8](repeating: 0, count: cg.width * cg.height * 4)
      bytes.withUnsafeMutableBytes { buffer in
        let context = CGContext(
          data: buffer.baseAddress, width: cg.width, height: cg.height,
          bitsPerComponent: 8, bytesPerRow: cg.width * 4,
          space: CGColorSpaceCreateDeviceRGB(),
          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.draw(cg, in: CGRect(x: 0, y: 0, width: cg.width, height: cg.height))
      }
      return stride(from: 3, to: bytes.count, by: 4).map { bytes[$0] }
    }
    for tick in 0...36 {
      view.position = 1 + Double(tick) / 10
      let ink = try alpha(.text)
      let glow = try alpha(.glow)
      let excess = zip(ink, glow).map { max(0, Int($0.1) - Int($0.0)) }.max() ?? 0
      XCTAssertLessThanOrEqual(excess, 2, "Halo anticipated the sung ink at \(view.position)")
    }
    view.position = 2.8
    view.highlightAlpha = 0
    XCTAssertEqual(try alpha(.glow).reduce(0) { $0 + Int($1) }, 0)
  }

  func testBackingVocalStaysInTheMeasuredGrayRangeOnItsOwnWordClock() throws {
    let view = SweptLyricUIView()
    view.configure(
      identity: UUID(), text: "You're gonna",
      words: [
        LyricWord(start: 1, end: 3, text: "You're"),
        LyricWord(start: 4, end: 5, text: "gonna"),
      ], size: 22, alignEnd: false)
    view.dimAlpha = 0.2
    view.highlightAlpha = 0.4
    view.animateLetters = false
    view.frame = CGRect(origin: .zero, size: view.measure(width: 260))
    let format = UIGraphicsImageRendererFormat()
    format.scale = 1
    let renderer = UIGraphicsImageRenderer(size: view.bounds.size, format: format)
    let font = LyricTypography.font(size: 22)
    let secondWordX =
      Int(
        ceil(
          ("You're " as NSString).size(
            withAttributes: [.font: font, .kern: 0]).width)) + 1
    for (time, expected) in [(0.0, 51), (3.0, 51), (5.0, 102)] {
      view.position = time
      let cg = try XCTUnwrap(renderer.image { _ in view.draw(view.bounds) }.cgImage)
      var bytes = [UInt8](repeating: 0, count: cg.width * cg.height * 4)
      bytes.withUnsafeMutableBytes { buffer in
        let context = CGContext(
          data: buffer.baseAddress, width: cg.width, height: cg.height,
          bitsPerComponent: 8, bytesPerRow: cg.width * 4, space: CGColorSpaceCreateDeviceRGB(),
          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.draw(cg, in: view.bounds)
      }
      var lastWordPeak = 0
      for offset in stride(from: 3, to: bytes.count, by: 4) {
        XCTAssertLessThanOrEqual(bytes[offset], 103, "Backing vocals must not flash white")
        if offset / 4 % cg.width >= secondWordX {
          lastWordPeak = max(lastWordPeak, Int(bytes[offset]))
        }
      }
      XCTAssertLessThanOrEqual(
        abs(lastWordPeak - expected), 1, "The second word must follow its own clock")
    }
  }

  func testFinalWordFinishesItsSweepWithoutAWhiteFlash() throws {
    let phrases: [(String, Double, [BitchPlay.LyricWord])] = [
      ("all", 240, [LyricWord(start: 1, end: 3, text: "all")]),
      (
        "Hold on to me", 145,
        [
          LyricWord(start: 1, end: 1.3, text: "Hold"),
          LyricWord(start: 1.3, end: 1.5, text: "on"),
          LyricWord(start: 1.5, end: 1.8, text: "to"),
          LyricWord(start: 1.8, end: 3, text: "me"),
        ]
      ),
      ("心の中", 240, [LyricWord(start: 1, end: 3, text: "心の中")]),
    ]
    for (text, width, words) in phrases {
      for alignEnd in [false, true] {
        let view = SweptLyricUIView()
        view.configure(
          identity: UUID(), text: text, words: words, size: 34, alignEnd: alignEnd)
        view.animateLetters = false
        view.frame = CGRect(origin: .zero, size: view.measure(width: width))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let renderer = UIGraphicsImageRenderer(size: view.bounds.size, format: format)
        func pixels(_ time: Double) throws -> [UInt8] {
          view.position = time
          let cg = try XCTUnwrap(renderer.image { _ in view.draw(view.bounds) }.cgImage)
          var bytes = [UInt8](repeating: 0, count: cg.width * cg.height * 4)
          bytes.withUnsafeMutableBytes { buffer in
            let context = CGContext(
              data: buffer.baseAddress, width: cg.width, height: cg.height,
              bitsPerComponent: 8, bytesPerRow: cg.width * 4, space: CGColorSpaceCreateDeviceRGB(),
              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            context.draw(cg, in: view.bounds)
          }
          return bytes
        }
        for end in words.map(\.end) {
          let before = try pixels(end - 0.001)
          let after = try pixels(end)
          let ink = stride(from: 3, to: after.count, by: 4).reduce(0) { $0 + Int(after[$1]) }
          let difference = zip(before, after).reduce(0) { $0 + abs(Int($1.0) - Int($1.1)) }
          let change = Double(difference) / Double(max(1, ink) * 4)
          print(
            "LYRIC_SWEEP_BOUNDARY text=\(text) alignEnd=\(alignEnd) time=\(end) change=\(change)")
          XCTAssertLessThan(
            change, 0.005,
            "The word boundary must not remove a visible feather in one frame: \(text), \(end)")
        }
      }
    }
  }

  func testFocusHandoverDimsTheSungInkWithoutWhiteningTheUnsungTail() throws {
    let view = SweptLyricUIView()
    view.configure(
      identity: UUID(), text: "Hold on",
      words: [
        LyricWord(start: 1, end: 3, text: "Hold"),
        LyricWord(start: 4, end: 5, text: "on"),
      ], size: 34, alignEnd: false)
    view.animateLetters = false
    view.position = 2
    view.frame = CGRect(origin: .zero, size: view.measure(width: 260))
    let format = UIGraphicsImageRendererFormat()
    format.scale = 1
    let renderer = UIGraphicsImageRenderer(size: view.bounds.size, format: format)
    var previous: [UInt8]?
    for highlight in [1.0, 0.9, 0.75, 0.6, 0.45] {
      view.highlightAlpha = highlight
      let cg = try XCTUnwrap(renderer.image { _ in view.draw(view.bounds) }.cgImage)
      var bytes = [UInt8](repeating: 0, count: cg.width * cg.height * 4)
      bytes.withUnsafeMutableBytes { buffer in
        let context = CGContext(
          data: buffer.baseAddress, width: cg.width, height: cg.height,
          bitsPerComponent: 8, bytesPerRow: cg.width * 4, space: CGColorSpaceCreateDeviceRGB(),
          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.draw(cg, in: view.bounds)
      }
      if let previous {
        for offset in stride(from: 3, to: bytes.count, by: 4) {
          XCTAssertLessThanOrEqual(
            bytes[offset], previous[offset], "Focus loss must never brighten ink")
          if offset / 4 % cg.width > 110 {

            XCTAssertLessThanOrEqual(
              abs(Int(bytes[offset]) - Int(previous[offset])), 1,
              "The unsung word must keep its dim underlay")
          }
        }
      }
      previous = bytes
    }
  }

  func testHeldLettersCanPaintPastBothAlignmentEdgesWithoutChangingWrapping() throws {
    let font = LyricTypography.font(size: 34)
    let text = "forever"
    let width = ceil((text as NSString).size(withAttributes: [.font: font, .kern: 0]).width)
    for alignEnd in [false, true] {
      let view = SweptLyricUIView()
      view.configure(
        identity: UUID(), text: text,
        words: [LyricWord(start: 1, end: 4, text: text)], size: 34, alignEnd: alignEnd,
        renderOutset: 16)
      let measured = view.measure(width: width + 32)
      let reference = SweptLyricUIView()
      reference.configure(
        identity: UUID(), text: text,
        words: [LyricWord(start: 1, end: 4, text: text)], size: 34, alignEnd: alignEnd)
      XCTAssertEqual(measured.height - 32, reference.measure(width: width).height)
      view.frame = CGRect(origin: .zero, size: measured)
      let format = UIGraphicsImageRendererFormat()
      format.scale = 1
      let renderer = UIGraphicsImageRenderer(size: measured, format: format)
      var outsideInk = 0
      for tick in 0..<32 {
        view.position = 1 + Double(tick) / 10
        let image = renderer.image { _ in view.draw(view.bounds) }
        let cg = try XCTUnwrap(image.cgImage)
        var bytes = [UInt8](repeating: 0, count: cg.width * cg.height * 4)
        bytes.withUnsafeMutableBytes { buffer in
          let context = CGContext(
            data: buffer.baseAddress, width: cg.width, height: cg.height,
            bitsPerComponent: 8, bytesPerRow: cg.width * 4, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
          context.draw(cg, in: CGRect(x: 0, y: 0, width: cg.width, height: cg.height))
        }
        for y in 0..<cg.height {
          for x in 0..<cg.width where x < 16 || x >= Int(width) + 16 {
            outsideInk += Int(bytes[(y * cg.width + x) * 4 + 3])
          }
        }
      }
      XCTAssertGreaterThan(
        outsideInk, 0, "Animated ink needs a real backing-store margin, alignEnd=\(alignEnd)")
    }
  }

  func testLongOhNeverReachesTheBackingStoreEdgesOnEitherAlignment() throws {
    let format = UIGraphicsImageRendererFormat()
    format.scale = 2
    let text = "Oh"
    let width = ceil(
      (text as NSString).size(withAttributes: [.font: LyricTypography.font(size: 34)]).width)
    for alignedEnd in [false, true] {
      let view = SweptLyricUIView()
      view.configure(
        identity: UUID(), text: text, words: [LyricWord(start: 1, end: 11, text: text)],
        size: 34, alignEnd: alignedEnd, renderOutset: 24)
      view.frame = CGRect(origin: .zero, size: view.measure(width: width + 48))
      let renderer = UIGraphicsImageRenderer(size: view.bounds.size, format: format)
      for tick in 0...120 {
        view.position = Double(tick) / 10
        for pass in [LyricRenderPass.text, .glow] {
          view.renderPass = pass
          let cg = try XCTUnwrap(renderer.image { _ in view.draw(view.bounds) }.cgImage)
          var bytes = [UInt8](repeating: 0, count: cg.width * cg.height * 4)
          bytes.withUnsafeMutableBytes { buffer in
            let context = CGContext(
              data: buffer.baseAddress, width: cg.width, height: cg.height,
              bitsPerComponent: 8, bytesPerRow: cg.width * 4,
              space: CGColorSpaceCreateDeviceRGB(),
              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            context.draw(cg, in: CGRect(x: 0, y: 0, width: cg.width, height: cg.height))
          }
          for y in 0..<cg.height {
            XCTAssertEqual(bytes[(y * cg.width) * 4 + 3], 0, "Left edge at \(view.position)")
            XCTAssertEqual(
              bytes[(y * cg.width + cg.width - 1) * 4 + 3], 0, "Right edge at \(view.position)")
          }
        }
      }
    }
  }

  func testIncreasingHaloMarginsDoesNotAdvanceTheHighlight() throws {
    let format = UIGraphicsImageRendererFormat()
    format.scale = 1
    for alignEnd in [false, true] {
      let identity = UUID()
      let views = [CGFloat(0), 16, 24].map { margin -> SweptLyricUIView in
        let view = SweptLyricUIView()
        view.configure(
          identity: identity, text: "Oh",
          words: [LyricWord(start: 1, end: 4, text: "Oh")], size: 34, alignEnd: alignEnd,
          renderOutset: margin)
        view.animateLetters = false
        view.frame = CGRect(origin: .zero, size: view.measure(width: 100 + margin * 2))
        return view
      }
      for tick in 0...120 {
        let time = 1 + Double(tick) / 40
        var reference: [UInt8]?
        for view in views {
          view.position = time
          let image = UIGraphicsImageRenderer(size: view.bounds.size, format: format)
            .image { _ in view.draw(view.bounds) }
          let cg = try XCTUnwrap(
            image.cgImage?.cropping(
              to: CGRect(
                x: view.renderOutset, y: view.renderOutset,
                width: 100, height: views[0].bounds.height)))
          var bytes = [UInt8](repeating: 0, count: cg.width * cg.height * 4)
          bytes.withUnsafeMutableBytes { buffer in
            let context = CGContext(
              data: buffer.baseAddress, width: cg.width, height: cg.height,
              bitsPerComponent: 8, bytesPerRow: cg.width * 4,
              space: CGColorSpaceCreateDeviceRGB(),
              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            context.draw(cg, in: CGRect(x: 0, y: 0, width: cg.width, height: cg.height))
          }
          let alpha = stride(from: 3, to: bytes.count, by: 4).map { bytes[$0] }
          if let reference {
            let largestDifference = zip(alpha, reference).map { abs(Int($0) - Int($1)) }.max() ?? 0

            XCTAssertLessThanOrEqual(
              largestDifference, 1, "The halo margin changed the sweep at \(time)")
          } else {
            reference = alpha
          }
        }
      }
    }
  }

  func testLongHeldWordKeepsAnimatingUntilAndroidsLastLetterHasSettled() {
    let text = "forever"
    let words = [BitchPlay.LyricWord(start: 1, end: 3, text: text)]
    let window = AndroidLyricTiming.window(text: text, words: words)
    let formerEstimate = 3.0 + 2 * 1.8
    XCTAssertEqual(window.lowerBound, 1)
    XCTAssertEqual(window.upperBound, 5.08, accuracy: 0.001)
    XCTAssertNotEqual(window.upperBound, formerEstimate)
    let animation = AndroidLyricAnimation(text: text, words: words.map(AndroidLyricTiming.word))
    let stillMoving = animation.sample(positionMs: 3200)
    XCTAssertGreaterThan(stillMoving.get(index: 1 + 6 * 4 + 3), 0.01)
    let settled = animation.sample(positionMs: Int64(window.upperBound * 1000) + 1)
    for character in 0..<text.utf16.count {
      let index = Int32(1 + character * 4)
      XCTAssertEqual(settled.get(index: index), 1)
      XCTAssertEqual(settled.get(index: index + 1), 0)
      XCTAssertEqual(settled.get(index: index + 2), 0)
      XCTAssertEqual(settled.get(index: index + 3), 0)
    }
    let ordinary = AndroidLyricTiming.window(
      text: "to", words: [BitchPlay.LyricWord(start: 1, end: 1.2, text: "to")])
    XCTAssertEqual(ordinary.upperBound, 1.9, accuracy: 0.001)
    let longWord = AndroidLyricTiming.window(
      text: "supercalifragilisticexpialidocious",
      words: [BitchPlay.LyricWord(start: 1, end: 3, text: "supercalifragilisticexpialidocious")])
    XCTAssertEqual(longWord.upperBound, 3.7, accuracy: 0.001)
  }

  func testHeldWordHaloSettlesAfterTheFinalWordWithoutErasingTheText() throws {
    let view = SweptLyricUIView()
    view.configure(
      identity: UUID(), text: "oh",
      words: [LyricWord(start: 1, end: 4, text: "oh")], size: 34, alignEnd: false)
    view.frame = CGRect(origin: .zero, size: view.measure(width: 180))
    view.layoutIfNeeded()
    let format = UIGraphicsImageRendererFormat()
    format.scale = 1
    let renderer = UIGraphicsImageRenderer(size: CGSize(width: 220, height: 90), format: format)
    func snapshot(_ time: Double, pass: LyricRenderPass) -> UIImage {
      view.position = time
      view.renderPass = pass
      return renderer.image { context in
        context.cgContext.translateBy(x: 20, y: 20)
        view.draw(view.bounds)
      }
    }
    func alphaSum(_ image: UIImage) throws -> Int {
      let cg = try XCTUnwrap(image.cgImage)
      var bytes = [UInt8](repeating: 0, count: cg.width * cg.height * 4)
      bytes.withUnsafeMutableBytes { buffer in
        let context = CGContext(
          data: buffer.baseAddress, width: cg.width, height: cg.height,
          bitsPerComponent: 8, bytesPerRow: cg.width * 4, space: CGColorSpaceCreateDeviceRGB(),
          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.draw(cg, in: CGRect(x: 0, y: 0, width: cg.width, height: cg.height))
      }
      return stride(from: 3, to: bytes.count, by: 4).reduce(0) { $0 + Int(bytes[$1]) }
    }
    XCTAssertEqual(try alphaSum(snapshot(0, pass: .glow)), 0)
    let held = try alphaSum(snapshot(2, pass: .glow))
    XCTAssertGreaterThan(held, 1000)
    let settled = try alphaSum(snapshot(10, pass: .glow))
    XCTAssertEqual(settled, 0)
    XCTAssertGreaterThan(try alphaSum(snapshot(10, pass: .text)), held)
    view.animateLetters = false
    XCTAssertEqual(try alphaSum(snapshot(2, pass: .glow)), 0)
  }

  func testShortWordsNeverAcquireTheHeldNoteHalo() throws {
    let view = SweptLyricUIView()
    view.configure(
      identity: UUID(), text: "to me",
      words: [
        LyricWord(start: 1, end: 1.2, text: "to"),
        LyricWord(start: 1.3, end: 1.5, text: "me"),
      ], size: 34, alignEnd: false)
    view.frame = CGRect(origin: .zero, size: view.measure(width: 180))
    view.renderPass = .glow
    let format = UIGraphicsImageRendererFormat()
    format.scale = 1
    let renderer = UIGraphicsImageRenderer(size: view.bounds.size, format: format)
    for time in [0.0, 1.1, 1.4, 1.8, 3] {
      view.position = time
      let image = renderer.image { _ in view.draw(view.bounds) }
      let bytes = try XCTUnwrap(image.cgImage?.dataProvider?.data) as Data
      XCTAssertTrue(bytes.allSatisfy { $0 == 0 }, "Unexpected halo at \(time)")
    }
  }
  func testCompactStripTruncatesToOneRowAndStillSweepsTheRealWords() throws {
    let view = SweptLyricUIView()
    view.configure(
      identity: UUID(), text: "Hold on to me forever",
      words: [
        LyricWord(start: 1, end: 3, text: "Hold"), LyricWord(start: 3, end: 4, text: "on"),
        LyricWord(start: 4, end: 4.5, text: "to"), LyricWord(start: 4.5, end: 5, text: "me"),
        LyricWord(start: 5, end: 7, text: "forever"),
      ], size: 16, alignEnd: false, maxLines: 1)
    let size = view.measure(width: 85)
    XCTAssertLessThan(size.height, 25)
    view.frame = CGRect(origin: .zero, size: size)
    view.animateLetters = false
    view.dimAlpha = 0.55
    let renderer = UIGraphicsImageRenderer(size: size)
    view.position = 0
    let before = renderer.image { _ in view.draw(view.bounds) }.pngData()
    view.position = 4
    let after = renderer.image { _ in view.draw(view.bounds) }.pngData()
    XCTAssertNotEqual(before, after)
    view.renderPass = .glow
    let empty = renderer.image { _ in view.draw(view.bounds) }
    XCTAssertTrue((try XCTUnwrap(empty.cgImage?.dataProvider?.data) as Data).allSatisfy { $0 == 0 })
  }

  func testTabletFeatherPersistsAcrossTheWordBoundaryAndSettlesAtTheEnd() throws {
    let view = SweptLyricUIView()
    view.configure(
      identity: UUID(), text: "WWW iii", words: [
        .init(start: 1, end: 2, text: "WWW"),
        .init(start: 3, end: 4, text: "iii"),
      ], size: 48, alignEnd: false)
    view.animateLetters = false
    let format = UIGraphicsImageRendererFormat()
    format.scale = 1
    let size = view.measure(width: 350)
    view.frame = CGRect(origin: .zero, size: size)
    let renderer = UIGraphicsImageRenderer(size: size, format: format)
    func ink(at position: Double, continuous: Bool) throws -> Int {
      view.usesContinuousSweep = continuous
      view.position = position
      let image = try XCTUnwrap(renderer.image { _ in view.draw(view.bounds) }.cgImage)
      var bytes = [UInt8](repeating: 0, count: image.width * image.height * 4)
      try bytes.withUnsafeMutableBytes { buffer in
        let context = try XCTUnwrap(CGContext(
          data: buffer.baseAddress, width: image.width, height: image.height,
          bitsPerComponent: 8, bytesPerRow: image.width * 4,
          space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(image, in: view.bounds)
      }
      return stride(from: 3, to: bytes.count, by: 4).reduce(0) { $0 + Int(bytes[$1]) }
    }
    let before = try ink(at: 1.99, continuous: true)
    let boundary = try ink(at: 2, continuous: true)
    XCTAssertLessThan(abs(boundary - before), 5000)
    XCTAssertEqual(try ink(at: 3, continuous: true), boundary)
    let partway = try ink(at: 3.5, continuous: true)
    let finished = try ink(at: 4, continuous: true)
    XCTAssertGreaterThan(partway, boundary + (finished - boundary) / 4)
    XCTAssertGreaterThan(finished, partway)
    XCTAssertEqual(finished, try ink(at: 4, continuous: false))
    XCTAssertEqual(try ink(at: 2, continuous: true), boundary)
  }

  func testWholeLineWrappingAndPixelsFollowActualWordTiming() throws {
    let view = SweptLyricUIView()
    view.configure(
      identity: UUID(), text: "Hold on to me",
      words: [
        LyricWord(start: 1, end: 3, text: "Hold"),
        LyricWord(start: 3, end: 3.4, text: "on"),
        LyricWord(start: 3.5, end: 3.7, text: "to"),
        LyricWord(start: 3.8, end: 5, text: "me"),
      ], size: 34, alignEnd: false)
    let wide = view.measure(width: 300)
    let narrow = view.measure(width: 120)
    XCTAssertGreaterThan(narrow.height, wide.height)
    XCTAssertGreaterThan(wide.height, 0)
    view.frame = CGRect(origin: .zero, size: wide)
    view.layoutIfNeeded()
    let format = UIGraphicsImageRendererFormat()
    format.scale = 1
    let renderer = UIGraphicsImageRenderer(size: wide, format: format)
    func snapshot(_ position: Double) -> Data? {
      view.position = position
      return renderer.image { _ in view.draw(view.bounds) }.pngData()
    }
    let before = try XCTUnwrap(snapshot(0))
    let sung = try XCTUnwrap(snapshot(2))
    let after = try XCTUnwrap(snapshot(10))
    XCTAssertNotEqual(before, sung)
    XCTAssertNotEqual(sung, after)
    XCTAssertNotEqual(before, after)
    for position in [2.0, 3.6, 4.1] {
      view.position = position
      let format = UIGraphicsImageRendererFormat()
      format.scale = 1
      func render(width: CGFloat) -> Data? {
        let size = view.measure(width: width)
        view.frame = CGRect(origin: .zero, size: size)
        view.layoutIfNeeded()
        return UIGraphicsImageRenderer(size: size, format: format)
          .image { _ in view.draw(view.bounds) }.pngData()
      }
      let original = try XCTUnwrap(render(width: 300))
      XCTAssertNotEqual(try XCTUnwrap(render(width: 120)), original)
      XCTAssertEqual(try XCTUnwrap(render(width: 300)), original)
      XCTAssertEqual(view.position, position)
    }
  }
}

private struct LyricFrameProbe: View {
  let observe: (Date) -> Void

  var body: some View {
    LyricsTimeline(paused: false) { frame in
      Color.clear.frame(width: 1, height: 1).onChange(of: frame.date) { _, newDate in observe(newDate) }
    }
  }
}

private struct LyricPositionProbe: View {
  @Environment(PlayerModel.self) private var player
  let capture: (Double) -> Void
  var body: some View {
    LyricsTimeline(paused: !player.isPlaying) { frame in
      Color.clear.onChange(of: frame.position, initial: true) { _, value in capture(value) }
    }.frame(height: 1)
  }
}
