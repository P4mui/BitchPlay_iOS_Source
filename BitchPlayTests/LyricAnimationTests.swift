import BitchPlayAudioCore
import XCTest

@testable import BitchPlay

final class BackingLyricPresentationTests: XCTestCase {
  func testEnclosingMarkersAreOnlyRemovedFromPresentationAndKeepUTF16SyllableClocks() {
    let vocal = LyricVocal(
      time: 1, text: "(café 𐐀)",
      words: [
        BitchPlay.LyricWord(
          start: 1, end: 2, text: "(café",
          syllables: [
            LyricSyllable(start: 1, end: 1.5, startCharacter: 0, endCharacter: 3),
            LyricSyllable(start: 1.5, end: 2, startCharacter: 3, endCharacter: 5),
          ]),
        BitchPlay.LyricWord(
          start: 2.3, end: 3, text: "𐐀)",
          syllables: [
            LyricSyllable(start: 2.3, end: 3, startCharacter: 0, endCharacter: 3)
          ]),
      ])
    XCTAssertEqual(vocal.text, "(café 𐐀)")
    XCTAssertEqual(vocal.words[0].text, "(café")
    XCTAssertEqual(vocal.presentationText, "café 𐐀")
    XCTAssertEqual(vocal.presentationWords.map(\.text), ["café", "𐐀"])
    XCTAssertEqual(vocal.presentationWords.map(\.start), [1, 2.3])
    XCTAssertEqual(vocal.presentationWords.map(\.end), [2, 3])
    XCTAssertEqual(vocal.presentationWords[0].syllables.map(\.startCharacter), [0, 2])
    XCTAssertEqual(vocal.presentationWords[0].syllables.map(\.endCharacter), [2, 4])
    XCTAssertEqual(vocal.presentationWords[0].syllables.map(\.start), [1, 1.5])
    XCTAssertEqual(vocal.presentationWords[1].syllables[0].endCharacter, 2)
  }

  func testStandaloneMarkersAndMeaningfulInternalParenthesesRemainDistinct() {
    let words = [
      BitchPlay.LyricWord(start: 1, end: 1.1, text: "("),
      BitchPlay.LyricWord(start: 1.1, end: 2, text: "echo"),
      BitchPlay.LyricWord(start: 2, end: 2.1, text: ")"),
    ]
    let vocal = LyricVocal(time: 1, text: "( echo )", words: words)
    XCTAssertEqual(vocal.presentationText, "echo")
    XCTAssertEqual(vocal.presentationWords.count, 1)
    XCTAssertEqual(vocal.presentationWords[0].start, 1.1)
    XCTAssertEqual(vocal.presentationWords[0].end, 2)
    for text in ["(call) and (reply)", "a (quiet) reply", "(unfinished"] {
      XCTAssertEqual(LyricVocal(time: 1, text: text, words: []).presentationText, text)
    }
    XCTAssertEqual(
      LyricVocal(time: 1, text: "(call (quietly))", words: []).presentationText, "call (quietly)")
    XCTAssertEqual(LyricVocal(time: 1, text: "（声）", words: []).presentationText, "声")
  }
}

final class LyricAnimationTests: XCTestCase {
  @MainActor
  func testMediumHeldWordMatchesTheCryForMeReference() throws {
    let sampler = LyricFrameSampler()
    sampler.configure(key: "medium-held-reference", text: "near", words: [
      .init(startMs: 93675, endMs: 95946, text: "near", syllables: [])
    ])
    var peaks = [Float](repeating: 1, count: 4)
    for time in stride(from: 93675, through: 96646, by: 8) {
      let frame = try XCTUnwrap(sampler.sample(positionMs: Int64(time)))
      for character in peaks.indices {
        peaks[character] = max(peaks[character], frame.values[1 + character * 4])
      }
    }

    let measured: [Float] = [34, 34, 34, 33]
    for character in peaks.indices {
      print("CRY_HELD_REFERENCE letter=\(character) predicted=\(29 * peaks[character]) measured=\(measured[character])")
      XCTAssertEqual(29 * peaks[character], measured[character], accuracy: 1.25)
    }
  }

  @MainActor
  func testNativeAnimationMatchesAndroidJVMEveryFiftyMilliseconds() throws {
    let fixture = try XCTUnwrap(
      Bundle(for: Self.self).url(
        forResource: "android-samples", withExtension: "tsv",
        subdirectory: "Fixtures/LyricAnimation"))
    let rows = try String(contentsOf: fixture, encoding: .utf8).split(separator: "\n")
    var animators: [String: AndroidLyricAnimation] = [:]
    var samplers: [String: LyricFrameSampler] = [:]
    var largestError: Float = 0
    for row in rows {
      let columns = row.split(separator: "\t")
      let text = String(columns[0])
      let duration = try XCTUnwrap(Int64(columns[1]))
      let position = try XCTUnwrap(Int64(columns[2]))
      let key = text + String(duration)
      let animator: AndroidLyricAnimation
      if let cached = animators[key] {
        animator = cached
      } else {
        animator = AndroidLyricAnimation(
          text: text,
          words: [
            BitchPlayAudioCore.LyricWord(
              startMs: 1000, endMs: 1000 + duration, text: text, syllables: [])
          ])
        animators[key] = animator
      }
      let expected = columns[3].split(separator: ",").compactMap { Float($0) }
      let result = animator.sample(positionMs: position)
      let sampler: LyricFrameSampler
      if let cached = samplers[key] {
        sampler = cached
      } else {
        sampler = LyricFrameSampler(style: .android)
        sampler.configure(
          key: key, text: text,
          words: [
            BitchPlayAudioCore.LyricWord(
              startMs: 1000, endMs: 1000 + duration, text: text, syllables: [])
          ])
        samplers[key] = sampler
      }
      let textFrame = try XCTUnwrap(sampler.sample(positionMs: position))
      let glowFrame = try XCTUnwrap(sampler.sample(positionMs: position))
      XCTAssertEqual(textFrame.values, glowFrame.values)
      XCTAssertEqual(Int(result.size), expected.count)
      for index in expected.indices {
        largestError = max(largestError, abs(result.get(index: Int32(index)) - expected[index]))
        largestError = max(largestError, abs(textFrame.get(index: Int32(index)) - expected[index]))
      }
    }
    XCTAssertEqual(rows.count, 5068)
    XCTAssertLessThanOrEqual(largestError, 0.00001)
    XCTAssertEqual(samplers.values.reduce(0) { $0 + $1.sampleCount }, rows.count)
    print("ANDROID_LYRIC_ANIMATION_PARITY samples=\(rows.count) maxError=\(largestError)")
  }
}

@MainActor
final class AppleLyricMotionTests: XCTestCase {
  func testHeldChorusScaleAndLiftMatchTheSuppliedRecording() throws {
    try compareHeldReference(
      text: "all", startMs: 60282, endMs: 63252, letters: ["a", "l1", "l2"],
      baseHeights: [56, 73, 73], baseTops: [825, 807, 807], rowMidpoint: 843)
  }

  func testAnotherHeldWordMatchesWithoutRetuningTheChorusProfile() throws {
    try compareHeldReference(
      text: "deep", startMs: 64841, endMs: 67784, letters: ["d", "e1", "e2", "p"],
      baseHeights: [73, 56, 56, 73], baseTops: [684, 701, 701, 701], rowMidpoint: 720)
  }

  private func compareHeldReference(
    text: String, startMs: Int64, endMs: Int64, letters: [String],
    baseHeights: [Double], baseTops: [Double], rowMidpoint: Double
  ) throws {
    let file = try XCTUnwrap(
      Bundle(for: Self.self).url(
        forResource: "rolling-chorus-\(text)", withExtension: "csv",
        subdirectory: "Fixtures/AppleMusicReference"))
    let rows = try String(contentsOf: file, encoding: .utf8).split(whereSeparator: \.isNewline)
      .dropFirst()
    let sampler = LyricFrameSampler()
    sampler.configure(
      key: "user-reference-\(text)", text: text,
      words: [
        BitchPlayAudioCore.LyricWord(startMs: startMs, endMs: endMs, text: text, syllables: [])
      ])
    var heightError = 0.0
    var topError = 0.0
    for row in rows {
      let columns = row.split(separator: ",")
      let position = try XCTUnwrap(Double(columns[1])) + 8.49
      let letter = try XCTUnwrap(letters.firstIndex(of: String(columns[2])))
      let frame = try XCTUnwrap(sampler.sample(positionMs: Int64((position * 1000).rounded())))
      let scale = Double(frame.values[1 + letter * 4])
      let rise = Double(frame.values[3 + letter * 4])
      let baseHeight = baseHeights[letter]
      let baseTop = baseTops[letter]
      let expectedHeight = try XCTUnwrap(Double(columns[6]))
      let expectedTop = try XCTUnwrap(Double(columns[4]))
      let predictedTop = baseTop - (rowMidpoint - baseTop) * (scale - 1) - 6 * rise
      heightError += pow(baseHeight * scale - expectedHeight, 2)
      topError += pow(predictedTop - expectedTop, 2)
    }
    let heightRMS = sqrt(heightError / Double(rows.count))
    let topRMS = sqrt(topError / Double(rows.count))
    print(
      "APPLE_REFERENCE_MOTION word=\(text) observations=\(rows.count) heightRMS=\(heightRMS) topRMS=\(topRMS) nativePixels"
    )
    XCTAssertEqual(rows.count, 720)

    XCTAssertLessThan(heightRMS, 1.5)
    XCTAssertLessThan(topRMS, 1.8)
  }

  func testHeldLettersSettleSmoothlyAndNeverReappearFromTheAndroidTail() throws {
    let sampler = LyricFrameSampler()
    sampler.configure(
      key: "settle", text: "all",
      words: [
        BitchPlayAudioCore.LyricWord(startMs: 1000, endMs: 4000, text: "all", syllables: [])
      ])
    var previous = try XCTUnwrap(sampler.sample(positionMs: 3999)).values
    for time in 4000...4800 {
      let values = try XCTUnwrap(sampler.sample(positionMs: Int64(time))).values
      for character in 0..<3 {
        for component in 0..<4 {
          let index = 1 + character * 4 + component
          XCTAssertLessThan(abs(values[index] - previous[index]), 0.02)
        }
      }
      previous = values
    }
    for time in [4800, 6000, 8000] {
      let values = try XCTUnwrap(sampler.sample(positionMs: Int64(time))).values
      for character in 0..<3 {
        let offset = 1 + character * 4
        XCTAssertEqual(values[offset], 1)
        XCTAssertEqual(values[offset + 1], 0)
        XCTAssertEqual(values[offset + 2], 0)
        XCTAssertEqual(values[offset + 3], 0)
      }
    }
  }
}
