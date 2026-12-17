import AVFoundation
import CoreHaptics
import XCTest

@testable import BitchPlay

final class MusicHapticsTests: XCTestCase {
  private func analyze(_ samples: [Float], channels: Int = 1, chunk: Int = 4096,
    invertedRight: Bool = false) -> MusicHapticTimeline {
    let format = AVAudioFormat(standardFormatWithSampleRate: 48000, channels: AVAudioChannelCount(channels))!
    var extractor = MusicHapticExtractor(sampleRate: 48000, channels: channels)
    for start in stride(from: 0, to: samples.count, by: chunk) {
      let count = min(chunk, samples.count - start)
      let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(count))!
      buffer.frameLength = AVAudioFrameCount(count)
      for channel in 0..<channels {
        for index in 0..<count {
          buffer.floatChannelData![channel][index] = samples[start + index] * (invertedRight && channel == 1 ? -1 : 1)
        }
      }
      extractor.consume(buffer)
    }
    return extractor.finish()
  }

  func testSilenceNeverCreatesHapticsAndAnAttackIsNotARepeatedBeat() {
    let silence = analyze(Array(repeating: 0, count: 48000))
    XCTAssertTrue(silence.frames.allSatisfy { $0 == .silent })
    let tone = (0..<48000).map { Float(0.3 * sin(2 * .pi * 90 * Double($0) / 48000)) }
    let result = analyze(tone)
    XCTAssertGreaterThan(result.sample(at: 0.5).intensity, 0.1)
    XCTAssertLessThanOrEqual(result.frames.filter { $0.transient > 0 }.count, 2)
    XCTAssertEqual(result.sample(at: -1), .silent)
    XCTAssertEqual(result.sample(at: 1), .silent)
  }

  func testAttacksSurviveBufferBoundariesAndOppositeStereoPhase() {
    let samples = (0..<48000).map { index -> Float in
      let local = Double(index % 12000) / 48000
      return local < 0.06 ? Float(0.4 * sin(2 * .pi * 90 * local)) : 0
    }
    let result = analyze(samples)
    XCTAssertEqual(result.frames, analyze(samples, chunk: 137).frames)
    XCTAssertEqual(result.frames, analyze(samples, channels: 2, chunk: 512, invertedRight: true).frames)
    let attacks = result.frames.enumerated().filter { $0.element.transient > 0 }.map { Double($0.offset) * 0.02 }
    for expected in [0.0, 0.25, 0.5, 0.75] {
      XCTAssertTrue(attacks.contains { abs($0 - expected) <= 0.04 }, "Missing attack at \(expected): \(attacks)")
    }
  }

  func testInvalidSamplesAreSilentAndStrongSignalsStayBounded() {
    let invalid = analyze(Array(repeating: [Float.nan, .infinity, -.infinity], count: 1000).flatMap { $0 })
    XCTAssertTrue(invalid.frames.allSatisfy { $0 == .silent })
    let loud = analyze(Array(repeating: 100, count: 48000))
    XCTAssertTrue(loud.frames.allSatisfy {
      $0.intensity.isFinite && (0...0.72).contains($0.intensity)
        && (0...0.85).contains($0.sharpness) && (0...0.85).contains($0.transient)
    })
  }

  func testWindowsFollowTempoAndDoNotRepeatAnAttackAtTheirBoundary() {
    var frames = Array(repeating: MusicHapticFrame(intensity: 0.4, sharpness: 0.3, transient: 0), count: 50)
    frames[20].transient = 0.7
    let timeline = MusicHapticTimeline(frames: frames, duration: 1)
    let fast = timeline.window(position: 0, rate: 2, duration: 0.3)
    XCTAssertEqual(fast.pulses.count, 1)
    XCTAssertEqual(fast.pulses[0].time, 0.2, accuracy: 0.0001)
    XCTAssertEqual(timeline.window(position: 0.2, rate: 1, duration: 0.2).pulses.count, 0)
    XCTAssertEqual(timeline.window(position: 0.4, rate: 1, duration: 0.2).pulses.count, 1)
    XCTAssertTrue(timeline.window(position: 0, rate: 0, duration: 0.2).points.isEmpty)
    XCTAssertTrue(timeline.window(position: .nan, rate: 1, duration: 0.2).points.isEmpty)
  }

  @MainActor
  func testGeneratedWindowsAreAcceptedByCoreHapticsAndContainNoAudioEvents() throws {
    var frames = Array(repeating: MusicHapticFrame(intensity: 0.4, sharpness: 0.3, transient: 0), count: 50)
    frames[2].transient = 0.7
    let timeline = MusicHapticTimeline(frames: frames, duration: 1)
    for rate in [0.5, 1, 1.25, 2] {
      let pattern = try timeline.pattern(position: 0, rate: rate, duration: 0.12)
      XCTAssertEqual(pattern.duration, 0.12, accuracy: 0.000001)
      let exported = try pattern.exportDictionary()
      let encoded = try JSONSerialization.data(withJSONObject: exported, options: [.sortedKeys])
      let text = String(decoding: encoded, as: UTF8.self)
      XCTAssertTrue(text.contains("HapticContinuous"))
      XCTAssertTrue(text.contains("HapticTransient"))
      XCTAssertFalse(text.contains("AudioContinuous"))
      XCTAssertFalse(text.contains("AudioCustom"))
    }
  }

  @MainActor
  func testOptInPersistsAndChangingRecordingClearsThePreviousAnalysis() async throws {
    let suite = "music-haptics-tests-" + UUID().uuidString
    let defaults = UserDefaults(suiteName: suite)!
    defer { defaults.removePersistentDomain(forName: suite) }
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".caf")
    defer { try? FileManager.default.removeItem(at: url) }
    let format = AVAudioFormat(standardFormatWithSampleRate: 48000, channels: 1)!
    let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 4800)!
    buffer.frameLength = 4800
    for index in 0..<4800 { buffer.floatChannelData![0][index] = 0 }
    do { let file = try AVAudioFile(forWriting: url, settings: format.settings); try file.write(from: buffer) }
    let haptics = MusicHapticsController(preferences: defaults, supported: true)
    XCTAssertFalse(haptics.enabled)
    haptics.setSource(url, recordingID: "first")
    XCTAssertNil(haptics.timeline)
    haptics.setEnabled(true)
    for _ in 0..<100 where haptics.timeline == nil { try await Task.sleep(for: .milliseconds(10)) }
    XCTAssertNotNil(haptics.timeline)
    XCTAssertEqual(haptics.status, .paused)
    XCTAssertTrue(MusicHapticsController(preferences: defaults, supported: false).enabled)
    haptics.setSource(nil, recordingID: "second")
    XCTAssertNil(haptics.timeline)
    XCTAssertFalse(haptics.active)
    haptics.setEnabled(false)
    XCTAssertFalse(defaults.bool(forKey: "music_haptics_enabled"))
    let unsupported = MusicHapticsController(preferences: nil, supported: false)
    unsupported.setEnabled(true)
    XCTAssertFalse(unsupported.enabled)
    XCTAssertEqual(unsupported.status, .unsupported)
  }
}
