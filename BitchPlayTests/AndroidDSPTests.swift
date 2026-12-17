import AVFoundation
import BitchPlayAudioCore
import Foundation
import XCTest

@testable import BitchPlay

final class AndroidDSPTests: XCTestCase {
  @MainActor
  func testAudioUnitRendersAndroidBitcrusherInThePlaybackGraph() throws {
    let engine = AVAudioEngine()
    let node = AVAudioPlayerNode()
    let effect = AndroidDSPFactory.make()
    let unit = try XCTUnwrap(effect.auAudioUnit as? AndroidDSPAudioUnit)
    unit.setEffects(["bitcrusher"])
    engine.attach(node)
    engine.attach(effect)
    let format = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 2)!
    engine.connect(node, to: effect, format: format)
    engine.connect(effect, to: engine.mainMixerNode, format: format)
    try engine.enableManualRenderingMode(.offline, format: format, maximumFrameCount: 1024)
    let input = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 4096)!
    input.frameLength = 4096
    for channel in 0..<2 { for frame in 0..<4096 { input.floatChannelData![channel][frame] = 0.3 } }
    node.scheduleBuffer(input)
    try engine.start()
    defer { engine.stop() }
    node.play()
    let output = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 1024)!
    XCTAssertEqual(try engine.renderOffline(1024, to: output), .success)
    let expected = Float(Int16((0.3125 * 32767).rounded(.towardZero))) / 32768
    XCTAssertEqual(output.floatChannelData![0][512], expected, accuracy: 0.0001)
    XCTAssertEqual(output.floatChannelData![1][512], expected, accuracy: 0.0001)
  }
  func testAllEffectsMatchUnmodifiedAndroidPCMReferenceAcrossChunks() throws {
    let effects = [
      "none", "radio", "bitcrusher", "wobble", "underwater", "telephone", "robot", "phaser",
      "stutter", "vibrato", "wahwah", "treble", "bass", "surround", "echo", "reverb", "chorus",
      "monster", "nightcore", "eightd", "vinyl", "karaoke", "punch", "scream", "crystal", "lofi",
      "teleport", "bass+echo+chorus",
    ]
    for channels in [1, 2] {
      let input = try samples("input-\(channels)")
      for effect in effects {
        let processor = AndroidEffectProcessor()
        processor.configure(rate: 44100, channels: Int32(channels))
        processor.seedNoise(seed: 123_456_789)
        for key in effect.split(separator: "+") {
          processor.toggleEffect(key: String(key), enabled: true)
        }
        var output = input
        output.withUnsafeMutableBufferPointer { buffer in
          var frame = 0
          let totalFrames = buffer.count / channels
          let chunkSizes = [1, 17, 256, 1024, 4096]
          var chunk = 0
          while frame < totalFrames {
            let count = min(chunkSizes[chunk % chunkSizes.count], totalFrames - frame)
            let pointer = buffer.baseAddress!.advanced(by: frame * channels)
            processor.processPCM16(
              address: Int64(Int(bitPattern: pointer)), sampleCount: Int32(count * channels))
            frame += count
            chunk += 1
          }
        }
        let expected = try samples("\(effect)-\(channels)")
        XCTAssertEqual(output.count, expected.count)
        let difference = zip(output, expected).map { abs(Int($0.0) - Int($0.1)) }
        let maximum = difference.max() ?? 0
        print("ANDROID_DSP_PARITY \(effect) channels=\(channels) maxLSB=\(maximum)")
        XCTAssertLessThanOrEqual(
          maximum, 1, "\(effect), \(channels) channels differs from Android PCM")
      }
    }
  }

  private func samples(_ name: String) throws -> [Int16] {
    let url = try XCTUnwrap(
      Bundle(for: Self.self).url(
        forResource: name, withExtension: "pcm", subdirectory: "Fixtures/AndroidDSP"))
    return try Data(contentsOf: url).withUnsafeBytes { Array($0.bindMemory(to: Int16.self)) }
  }
}
