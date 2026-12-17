import XCTest

@testable import BitchPlay

final class LyricFocusTests: XCTestCase {
  func testTabletPlainPhraseKeepsItsCenterAsLinesWrap() {
    for height: CGFloat in [72, 129, 150] {
      let anchor = LyricTiming.tabletPhraseAnchor(height: height, viewport: 692)
      XCTAssertEqual((692 - height) * anchor + height / 2, 692 * 0.34, accuracy: 0.01)
    }
    XCTAssertEqual(470 * LyricTiming.tabletPhraseAnchor(height: 222, viewport: 692) + 111, 692 * 0.33, accuracy: 0.01)
    XCTAssertEqual(LyricTiming.tabletPhraseAnchor(height: 700, viewport: 692), 0.287)
    XCTAssertEqual(LyricTiming.tabletPhraseAnchor(height: 72, viewport: 0), 0.287)
  }

  func testTabletShortOpeningWordBrightensWithoutReversingTheSweep() {
    for width in [9.0, 18, 88] {
      var last = -Double.infinity
      for frame in 0...240 {
        let travel = Double(frame) / 2
        let softness = LyricTiming.tabletEntranceFeather(width: width, travel: travel, maximum: 21)
        XCTAssertLessThanOrEqual(softness, 21)
        XCTAssertGreaterThanOrEqual(travel - softness, last)
        last = travel - softness
        if travel == width { XCTAssertGreaterThanOrEqual(last, width * 0.64) }
        if travel == 120 { XCTAssertEqual(softness, 21) }
      }
    }
  }

  @MainActor
  func testChangingRecordingRejectsTheOldDisplayFrameWithoutInvalidatingMetadataEdits() {
    let player = PlayerModel(scrobblePreferences: nil, hapticsPreferences: nil, soundPreferences: nil)
    defer { player.stop() }
    player.queue = [Song(videoId: "first", title: "First", artist: "Test"),
      Song(videoId: "second", title: "Second", artist: "Test")]
    player.index = 0
    let clock = LyricFrameClock()
    clock.publish(.init(date: .now, position: 15, playbackRevision: player.presentationRevision))
    XCTAssertTrue(clock.matches(player))
    player.queue[0].title = "Corrected metadata"
    XCTAssertTrue(clock.matches(player))
    player.index = 1
    XCTAssertFalse(clock.matches(player))
    clock.publish(.init(date: .now, position: 0, playbackRevision: player.presentationRevision))
    XCTAssertTrue(clock.matches(player))
    player.queue[1] = Song(videoId: "replacement", title: "Replacement", artist: "Test")
    XCTAssertFalse(clock.matches(player))
  }

  func testInstrumentalGapHoldsItsAnchorUntilTheVocalCue() {
    let lines = [
      LyricLine(time: 0, text: ""),
      LyricLine(time: 4, text: "Incoming", words: [.init(start: 4, end: 6, text: "Incoming")]),
    ]
    XCTAssertEqual(LyricTiming.presentationFocus(lines, position: 3.93), 0)
    XCTAssertEqual(LyricTiming.presentationFocus(lines, position: 4), 1)
  }

  func testOverlappingVoicesRemainActiveUntilTheirOwnEnds() {
    let lines = [
      LyricLine(time: 1, text: "First voice", sungUntil: 6),
      LyricLine(time: 2, text: "Second voice", sungUntil: 5),
      LyricLine(time: 3, text: "Third voice", sungUntil: 4),
      LyricLine(time: 7, text: "Following line"),
    ]
    XCTAssertEqual(LyricTiming.activeRows(lines, position: 0), [])
    XCTAssertEqual(LyricTiming.activeRows(lines, position: 3.5), [0, 1, 2])
    XCTAssertEqual(LyricTiming.activeRows(lines, position: 5.5), [0, 2])
    XCTAssertEqual(LyricTiming.activeRows(lines, position: 6.5), [2])
    XCTAssertEqual(LyricTiming.activeRows(lines, position: 7), [3])
  }
  func testUntimedEndsNeverKeepEarlierLinesActive() {
    let lines = [LyricLine(time: 1, text: "First"), LyricLine(time: 2, text: "Second")]
    XCTAssertEqual(LyricTiming.activeRows(lines, position: 2.5), [1])
  }
  func testPresentationClockNeverReusesAnotherTracksIndices() {
    let first = [LyricLine(time: 1, text: "Old")]
    let second = [LyricLine(time: 1, text: "New")]
    let oldClock = LyricPresentationSnapshot(lines: first, position: 2)
    let newClock = LyricPresentationSnapshot(lines: second, position: 2)
    XCTAssertNotEqual(oldClock.documentID, newClock.documentID)
    XCTAssertNotEqual(oldClock, newClock)
  }

  func testDisplayRateSamplerMatchesCueTimingAt60And120HzAndAfterSeeking() {
    let lines = [
      LyricLine(time: 0, text: ""),
      LyricLine(time: 1, text: "Lead", words: [.init(start: 1, end: 2, text: "Lead")],
        background: .init(time: 1.5, text: "Echo", words: [.init(start: 1.5, end: 4, text: "Echo")]),
        sungUntil: 2),
      LyricLine(time: 3, text: "Held", words: [.init(start: 3, end: 5, text: "Held")]),
      LyricLine(time: 5.2, text: "Line only"),
      LyricLine(time: 5.4, text: "Quick", words: [.init(start: 5.4, end: 5.6, text: "Quick")]),
      LyricLine(time: 5.6, text: "Quick again", words: [.init(start: 5.6, end: 5.8, text: "Quick again")]),
    ]
    for refreshRate in [60, 120] {
      let sampler = LyricPresentationSampler()
      let positions = (0...(6 * refreshRate)).map { Double($0) / Double(refreshRate) }
      for position in positions + [3.25, 1.1, 5.5, 0.2, 6.0] {
        XCTAssertEqual(sampler.sample(lines: lines, position: position),
          LyricPresentationSnapshot(lines: lines, position: position), "Frame at \(position)s")
      }
      let replacement = lines.map { LyricLine(time: $0.time + 3, text: $0.text) }
      XCTAssertEqual(sampler.sample(lines: replacement, position: 6),
        LyricPresentationSnapshot(lines: replacement, position: 6))
    }
  }

  func testFastWordClockInterpolatesAudioBufferBoundariesAt120Hz() {
    let refreshRate = 120.0
    let playbackRate = 1.25
    let bufferDuration = 512.0 / 48_000
    let positions = (0...120).map { frame in
      let target = Double(frame) / refreshRate
      let render = floor(target / bufferDuration) * bufferDuration
      return PlaybackPresentationClock.renderedPosition(render * playbackRate,
        elapsed: target - render, rate: playbackRate, duration: 2)
    }
    for (before, after) in zip(positions, positions.dropFirst()) {
      XCTAssertEqual(after - before, playbackRate / refreshRate, accuracy: 0.000_001)
    }
  }

  @MainActor
  func testTabletDisplayClockKeepsOneDirectionAcrossSmallClockCorrections() {
    let continuity = TabletLyricFrameContinuity()
    let first = continuity.publish(.init(date: .now, position: 9.02, playbackRevision: 4))
    XCTAssertEqual(first.position, 9.02)
    XCTAssertEqual(continuity.stablePosition(8.99, revision: 4), 9.02)
    let corrected = continuity.publish(.init(date: .now, position: 8.98, playbackRevision: 4))
    XCTAssertEqual(corrected.position, 9.02)
    let next = continuity.publish(.init(date: .now, position: 9.07, playbackRevision: 4))
    XCTAssertEqual(next.position, 9.07)
    let seek = continuity.publish(.init(date: .now, position: 3, playbackRevision: 5))
    XCTAssertEqual(seek.position, 3)
    XCTAssertEqual(continuity.stablePosition(2.5, revision: 5), 2.5)
  }

  func testWordFocusMovesTheDimPhraseBeforeItsVocalClockStarts() {
    let lines = [
      LyricLine(time: 1, text: "First", words: [.init(start: 1, end: 3.9, text: "First")]),
      LyricLine(time: 4, text: "Incoming", words: [.init(start: 4, end: 6, text: "Incoming")]),
    ]
    XCTAssertEqual(LyricTiming.presentationFocus(lines, position: 3.5), 0)
    XCTAssertEqual(LyricTiming.presentationFocus(lines, position: 3.54), 0)
    XCTAssertEqual(LyricTiming.presentationFocus(lines, position: 3.56), 1)
    XCTAssertEqual(LyricTiming.activeRows(lines, position: 3.8), [0])
    XCTAssertEqual(LyricTiming.presentationFocus(lines, position: 3.93), 1)
    XCTAssertEqual(LyricTiming.activeRows(lines, position: 4.1), [1])
    XCTAssertEqual(LyricTiming.presentationFocus(lines, position: 4.1), 1)
    let untimed = [LyricLine(time: 1, text: "First"), LyricLine(time: 4, text: "Incoming")]
    XCTAssertEqual(LyricTiming.presentationFocus(untimed, position: 3.99), 0)
    XCTAssertEqual(LyricTiming.presentationFocus(untimed, position: 4), 1)
  }

  func testTabletPreparesBlindingLightsChorusDuringTheHeldNote() {
    let outgoing = LyricLine(time: 56.503, text: "Gone", words: [.init(start: 58.916, end: 60.964, text: "Gone")],
      sungUntil: 60.964)
    let incoming = LyricLine(time: 60.964, text: "I", words: [.init(start: 60.964, end: 61.13, text: "I")])
    let lines = [outgoing, incoming]
    let sampler = LyricPresentationSampler(forTablet: true)
    XCTAssertEqual(sampler.sample(lines: lines, position: 60.53).focus, 0)
    let preview = sampler.sample(lines: lines, position: 60.56)
    XCTAssertEqual(preview.focus, 1)
    XCTAssertEqual(preview.activeRows, [0])
    XCTAssertEqual(sampler.sample(lines: lines, position: 60.95).activeRows, [0])
    XCTAssertEqual(sampler.sample(lines: lines, position: 60.97).activeRows, [1])
    XCTAssertEqual(LyricTiming.presentationFocus(lines, position: 60.62), 0)

    var supported = outgoing
    supported.background = .init(time: 60.5, text: "Echo", words: [.init(start: 60.5, end: 60.92, text: "Echo")])
    XCTAssertEqual(LyricTiming.presentationFocus([supported, incoming], position: 60.89, forTablet: true), 0)
    XCTAssertEqual(LyricTiming.presentationFocus([supported, incoming], position: 60.93, forTablet: true), 1)
  }

  func testTabletBreathDoesNotDoubleTheAnticipationOfAHeldWord() {
    var previous = LyricLine(time: 1, text: "One", words: [.init(start: 1, end: 3, text: "One")])
    let next = LyricLine(time: 4.1, text: "Two", words: [.init(start: 4.1, end: 4.4, text: "Two")])
    let lines = [previous, next]
    XCTAssertEqual(LyricTiming.presentationFocus(lines, position: 3.09, forTablet: true), 0)
    XCTAssertEqual(LyricTiming.presentationFocus(lines, position: 3.11, forTablet: true), 1)
    XCTAssertEqual(LyricTiming.activeRows(lines, position: 4.09), [0])
    XCTAssertEqual(LyricTiming.activeRows(lines, position: 4.1), [1])
    XCTAssertEqual(LyricTiming.nextPresentationBoundary(lines, after: 2, activeRows: [0], forTablet: true),
      3.1, accuracy: 0.0001)
    previous.background = .init(time: 3, text: "Echo", words: [.init(start: 3, end: 3.9, text: "Echo")])
    XCTAssertEqual(LyricTiming.presentationFocus([previous, next], position: 3.89, forTablet: true), 0)
    XCTAssertEqual(LyricTiming.presentationFocus([previous, next], position: 3.91, forTablet: true), 1)
  }

  func testTabletPausedSeekKeepsTheSungPhraseDuringThePreviewWindow() {
    let outgoing = LyricLine(time: 56.503, text: "Gone",
      words: [.init(start: 58.916, end: 60.964, text: "Gone")], sungUntil: 60.964)
    let incoming = LyricLine(time: 60.964, text: "I", words: [.init(start: 60.964, end: 61.13, text: "I")])
    let lines = [outgoing, incoming]
    let sampler = LyricPresentationSampler(forTablet: true)
    let preview = sampler.sample(lines: lines, position: 60.62)
    XCTAssertEqual(preview.focus, 1)
    XCTAssertEqual(preview.holdingCurrentCue().focus, 0)
    XCTAssertEqual(preview.holdingCurrentCue().activeRows, [0])
    XCTAssertEqual(sampler.sample(lines: lines, position: 60.62).focus, 1)
    XCTAssertEqual(sampler.sample(lines: lines, position: 60.97).holdingCurrentCue().focus, 1)
  }

  func testTabletTappingTheFirstCueSurvivesAudioSampleRoundingWithAnOffset() {
    var settings = Settings()
    settings.setLyricsOffset(2300)
    let lines = [LyricLine(time: 0, text: "First"), LyricLine(time: 3, text: "Second")]
    XCTAssertNil(LyricTiming.presentationFocus(lines, position: settings.tabletLyricsPosition(0),
      forTablet: true))

    for sampleRate in [44_100.0, 48_000.0] {
      let floored = (settings.lyricsSeekTarget(0) * sampleRate).rounded(.down) / sampleRate
      XCTAssertLessThan(settings.tabletLyricsPosition(floored), 0)
      let landed = (settings.tabletLyricsSeekTarget(0) * sampleRate).rounded(.down) / sampleRate
      XCTAssertEqual(LyricTiming.presentationFocus(lines, position: settings.tabletLyricsPosition(landed),
        forTablet: true), 0)
    }

    settings.setLyricsOffset(-2300)
    XCTAssertEqual(settings.tabletLyricsSeekTarget(0), 0)
  }

  func testWordPreviewNeverSkipsRapidPhrases() {
    let lines = [1.0, 1.2, 1.4, 1.6].map { cue in
      LyricLine(time: cue, text: "Quick", words: [.init(start: cue, end: cue + 0.2, text: "Quick")])
    }
    XCTAssertEqual(LyricTiming.presentationFocus(lines, position: 1.03), 0)
    XCTAssertEqual(LyricTiming.presentationFocus(lines, position: 1.17), 1)
    XCTAssertEqual(LyricTiming.presentationFocus(lines, position: 1.23), 1)
    XCTAssertEqual(LyricTiming.presentationFocus(lines, position: 1.37), 2)
  }

  func testFollowingPhraseArrivesAtTheVocalEndThenWaitsDimThroughTheRest() {
    let lines = [
      LyricLine(time: 1, text: "Finished", words: [.init(start: 1, end: 2.2, text: "Finished")],
        sungUntil: 2.2),
      LyricLine(time: 4.5, text: "Following", words: [.init(start: 4.5, end: 6, text: "Following")]),
    ]
    XCTAssertEqual(LyricTiming.presentationFocus(lines, position: 2.19), 0)
    XCTAssertEqual(LyricTiming.presentationFocus(lines, position: 2.2), 1)
    XCTAssertEqual(LyricTiming.presentationFocus(lines, position: 3), 1)
    XCTAssertFalse(LyricTiming.activeRows(lines, position: 3).contains(1))
    XCTAssertTrue(LyricTiming.activeRows(lines, position: 4.5).contains(1))
  }

  func testPreviewWaitsForTheBackingWordsToFinish() {
    let lines = [
      LyricLine(time: 1, text: "Lead", words: [.init(start: 1, end: 2, text: "Lead")],
        background: .init(time: 1.5, text: "Echo", words: [.init(start: 1.5, end: 4, text: "Echo")]),
        sungUntil: 2),
      LyricLine(time: 4.5, text: "Following", words: [.init(start: 4.5, end: 6, text: "Following")]),
    ]
    XCTAssertEqual(LyricTiming.presentationFocus(lines, position: 2), 0)
    XCTAssertEqual(LyricTiming.presentationFocus(lines, position: 3.99), 0)
    XCTAssertEqual(LyricTiming.presentationFocus(lines, position: 4), 1)
    XCTAssertTrue(LyricTiming.activeRows(lines, position: 3).contains(0))
    XCTAssertFalse(LyricTiming.activeRows(lines, position: 3).contains(1))
  }

  func testOverlappingBackingWordsKeepTheCurrentLineFocusedPastTheNextEntrance() {
    let lines = [
      LyricLine(time: 1, text: "Lead", words: [.init(start: 1, end: 2, text: "Lead")],
        background: .init(time: 1.5, text: "Echo", words: [.init(start: 1.5, end: 4, text: "Echo")])),
      LyricLine(time: 3, text: "Following", words: [.init(start: 3, end: 5, text: "Following")]),
    ]
    let sampler = LyricPresentationSampler()
    XCTAssertEqual(sampler.sample(lines: lines, position: 3.2).focus, 0)
    XCTAssertEqual(sampler.sample(lines: lines, position: 3.2).activeRows, [0, 1])
    XCTAssertEqual(sampler.sample(lines: lines, position: 4).focus, 1)
  }

  func testChangingRapCadenceFinishesBeforeTheNextDimPreview() {
    let lines = [1.0, 1.2, 1.5, 1.8].map { cue in
      LyricLine(time: cue, text: "Quick", words: [.init(start: cue, end: cue + 0.2, text: "Quick")])
    }

    let duration = LyricTiming.handoverDuration(lines, index: 1, travel: 110)
    XCTAssertLessThanOrEqual(duration * 1.18, 0.200001)
  }

  func testCryForMeRestsFollowTheOutgoingWordInsteadOfAFixedIncomingLead() {
    let lines = [
      LyricLine(time: 90.365, text: "Don't interfere", words: [
        .init(start: 90.758, end: 92.349, text: "interfere")
      ]),
      LyricLine(time: 92.378, text: "The end is near", words: [
        .init(start: 93.675, end: 95.946, text: "near")
      ]),
      LyricLine(time: 96.389, text: "The crowd will scream", words: [
        .init(start: 96.389, end: 96.722, text: "The")
      ]),
    ]
    XCTAssertEqual(LyricTiming.presentationFocus(lines, position: 91.99), 0)
    XCTAssertEqual(LyricTiming.presentationFocus(lines, position: 92), 1)
    XCTAssertEqual(LyricTiming.presentationFocus(lines, position: 95.59), 1)
    XCTAssertEqual(LyricTiming.presentationFocus(lines, position: 95.60), 2)
    XCTAssertFalse(LyricTiming.activeRows(lines, position: 95.8).contains(2))
  }

  func testLineOnlyLongTravelSlowsDownWithoutLosingThePlaybackTempo() {
    let lines = [
      LyricLine(time: 1, text: "First"),
      LyricLine(time: 6, text: "Following"),
    ]
    let short = LyricTiming.handoverDuration(lines, index: 0, travel: 110)
    let long = LyricTiming.handoverDuration(lines, index: 0, travel: 191)
    XCTAssertGreaterThan(long, short)
    XCTAssertEqual(short, 0.65, accuracy: 0.0001)
    XCTAssertLessThanOrEqual(long, 1.1)
    XCTAssertEqual(
      LyricTiming.handoverDuration(lines, index: 0, travel: 191, playbackRate: 2),
      long / 2, accuracy: 0.0001)
  }

  func testWordHandoverDoesNotStretchLongRowsPastTheMeasuredNativeRises() {
    let lines = [
      LyricLine(time: 92.378, text: "The end is near", words: [
        .init(start: 92.378, end: 95.946, text: "The end is near")
      ]),
      LyricLine(time: 96.389, text: "The crowd will scream", words: [
        .init(start: 96.389, end: 98.2, text: "The crowd will scream")
      ]),
      LyricLine(time: 98.402, text: "I block my ears"),
    ]
    let first = LyricTiming.handoverDuration(lines, index: 0, travel: 66)
    let second = LyricTiming.handoverDuration(lines, index: 1, travel: 66)

    XCTAssertEqual(first * 1.18, 0.45, accuracy: 0.06)
    XCTAssertEqual(second * 1.18, 0.51, accuracy: 0.06)
    XCTAssertEqual(
      LyricTiming.handoverDuration(lines, index: 0, travel: 190), first, accuracy: 0.0001)
    XCTAssertEqual(
      LyricTiming.handoverDuration(lines, index: 0, travel: 190, playbackRate: 2),
      first / 2, accuracy: 0.0001)
    XCTAssertEqual(LyricTiming.handoverDuration(lines, index: 2), 0.65)
  }

  func testFastPhrasesFinishTheirStaggerBeforeTheFollowingCue() {
    let lines = [
      LyricLine(time: 1, text: "First", words: [.init(start: 1, end: 1.3, text: "First")]),
      LyricLine(time: 1.3, text: "Incoming"),
      LyricLine(time: 4, text: "Following"),
    ]
    XCTAssertLessThanOrEqual(LyricTiming.handoverDuration(lines, index: 0) * 1.18, 0.300001)
    XCTAssertEqual(LyricTiming.handoverDuration(lines, index: 1), 0.65)
    XCTAssertEqual(LyricTiming.handoverDuration(lines, index: 2), 0.65)
  }

  func testTabletFollowUsesUpcomingFocusBeforeItsVocalCue() {
    let lines = [
      LyricLine(time: 1, text: "First", words: [.init(start: 1, end: 1.18, text: "First")]),
      LyricLine(time: 1.4, text: "Following", words: [.init(start: 1.4, end: 2, text: "Following")]),
    ]
    XCTAssertEqual(LyricTiming.tabletFollowDuration(lines, index: 0, position: 1, playbackRate: 1),
      0.135, accuracy: 0.0001)
    XCTAssertEqual(LyricTiming.tabletFollowDuration(lines, index: 0, position: 1, playbackRate: 2),
      0.0675, accuracy: 0.0001)
  }

  func testTabletFollowSkipsDuplicateStartsAndKeepsShortTransitionsSmooth() {
    let lines = [1.0, 1.0, 1.3].map { LyricLine(time: $0, text: "Quick phrase") }
    XCTAssertEqual(LyricTiming.tabletFollowDuration(lines, index: 0, position: 1, playbackRate: 2),
      0.15, accuracy: 0.0001)
    XCTAssertEqual(LyricTiming.tabletFollowDuration(lines, index: 1, position: 1.29, playbackRate: 2),
      0.065, accuracy: 0.0001)
    XCTAssertEqual(LyricTiming.tabletFollowDuration(lines, index: 2, position: 1.3, playbackRate: 1),
      0.59, accuracy: 0.0001)
    XCTAssertEqual(LyricTiming.tabletFollowDuration(lines, index: 2, position: 1.3, playbackRate: 2),
      0.295, accuracy: 0.0001)
  }

  func testTabletPhraseTravelDeceleratesWithoutReversingOrSnapping() {
    let samples = (0...60).map { LyricTiming.tabletPhraseTravel(at: Double($0) / 60) }
    let steps = zip(samples, samples.dropFirst()).map { previous, next in next - previous }
    XCTAssertEqual(samples.first, 0)
    XCTAssertEqual(samples.last, 1)
    XCTAssertTrue(steps.allSatisfy { $0 > 0 })
    XCTAssertGreaterThan(steps[19], steps[40])
    XCTAssertGreaterThan(steps[40], steps[54])
    XCTAssertLessThan(steps[59], 0.0001)
  }

  func testTabletFollowGivesLongWrappedPhrasesMoreTimeWithoutMissingTheNextCue() {
    let lines = [
      LyricLine(time: 1, text: "First", words: [.init(start: 1, end: 2, text: "First")]),
      LyricLine(time: 3, text: "Second"),
    ]
    let short = LyricTiming.tabletFollowDuration(lines, index: 0, position: 1,
      playbackRate: 1, travelFraction: 0.10)
    let long = LyricTiming.tabletFollowDuration(lines, index: 0, position: 1,
      playbackRate: 1, travelFraction: 0.22)
    XCTAssertGreaterThan(long, short + 0.10)
    XCTAssertEqual(LyricTiming.tabletFollowDuration(lines, index: 0, position: 2.85,
      playbackRate: 2, travelFraction: 0.22), 0.075, accuracy: 0.0001)
  }

  func testTabletRetargetingPreservesForwardSpeedAndSettlesAtRest() {
    let initialSlope = 1.8
    let step = 0.00001
    XCTAssertEqual(LyricTiming.tabletPhraseTravel(at: step, initialSlope: initialSlope) / step,
      initialSlope, accuracy: 0.001)
    XCTAssertEqual(LyricTiming.tabletPhraseSpeed(at: 1, initialSlope: initialSlope), 0)
    for slope in [0.0, initialSlope, 3.0, 9.0] {
      let samples = (0...60).map { LyricTiming.tabletPhraseTravel(at: Double($0) / 60, initialSlope: slope) }
      XCTAssertEqual(samples.first, 0)
      XCTAssertEqual(samples.last, 1)
      XCTAssertTrue(zip(samples, samples.dropFirst()).allSatisfy { $0 < $1 })
    }
  }

  func testTabletLyricsKeepActiveVoicesSharpAndDeemphasizeTextByDistance() {
    let active = TabletLyricDepth(rowsFromFocus: -1, active: true, browsing: false,
      synced: true, allowsBlur: true)
    let outgoing = TabletLyricDepth(rowsFromFocus: -1, active: false, browsing: false,
      synced: true, allowsBlur: true)
    let upcoming = TabletLyricDepth(rowsFromFocus: 1, active: false, browsing: false,
      synced: true, allowsBlur: true)
    let distant = TabletLyricDepth(rowsFromFocus: 3, active: false, browsing: false,
      synced: true, allowsBlur: true)
    XCTAssertEqual(active.blurRadius, 0)
    XCTAssertGreaterThan(outgoing.blurRadius, upcoming.blurRadius)
    XCTAssertLessThan(outgoing.opacity, upcoming.opacity)
    XCTAssertGreaterThan(distant.blurRadius, upcoming.blurRadius)
    XCTAssertLessThan(distant.opacity, upcoming.opacity)
  }

  func testTabletLyricsAreSharpDuringManualReadingAndWhenTheBlurIsDisabled() {
    let browsing = TabletLyricDepth(rowsFromFocus: 4, active: false, browsing: true,
      synced: true, allowsBlur: true)
    let withoutBlur = TabletLyricDepth(rowsFromFocus: 4, active: false, browsing: false,
      synced: true, allowsBlur: false)
    let unsynced = TabletLyricDepth(rowsFromFocus: -3, active: false, browsing: false,
      synced: false, allowsBlur: true)
    XCTAssertEqual(browsing.blurRadius, 0)
    XCTAssertEqual(withoutBlur.blurRadius, 0)
    XCTAssertEqual(unsynced.blurRadius, 0)
    XCTAssertGreaterThan(browsing.opacity, withoutBlur.opacity)
  }

  func testTabletInstrumentalDotsFillInOrderAndFadeBeforeTheNextVoice() {
    let start = 6.0
    let end = 26.0
    func cue(at position: Double, motion: Bool = true) -> TabletInstrumentalProgress {
      .init(start: start, end: end, position: position, motion: motion)
    }

    XCTAssertEqual((0..<3).map(cue(at: start).fill), [0, 0, 0])
    XCTAssertGreaterThan(cue(at: 8).fill(of: 0), 0)
    XCTAssertEqual(cue(at: 8).fill(of: 1), 0)
    XCTAssertEqual(cue(at: 18).fill(of: 1), 1, accuracy: 0.0001)
    XCTAssertEqual(cue(at: 18).fill(of: 2), 0, accuracy: 0.0001)
    XCTAssertEqual((0..<3).map(cue(at: 24).fill), [1, 1, 1])
    XCTAssertGreaterThan(cue(at: 25.55).opacity, 0)
    XCTAssertLessThan(cue(at: 25.55).opacity, 1)
    XCTAssertEqual(cue(at: 25.75).opacity, 0)
    XCTAssertNotEqual(cue(at: 12).scale, cue(at: 13).scale)
    XCTAssertEqual(cue(at: 12, motion: false).scale, 1)
  }

  func testTabletInstrumentalCueKeepsItsCenterAndContractsAtTheVocal() {
    for rate in [60, 120] {
      let duration = 27.395
      let release = duration - TabletInstrumentalProgress.releaseLead(for: duration)
      let samples = (0...Int(duration * Double(rate))).map { frame in
        TabletInstrumentalProgress(start: 0, end: duration, position: Double(frame) / Double(rate), motion: true)
      }
      let stable = samples.prefix(Int((release - 0.4) * Double(rate)))
      XCTAssertEqual(stable.map(\.diameter).min() ?? 0, 10.92, accuracy: 0.1)
      XCTAssertEqual(stable.map(\.diameter).max() ?? 0, 14.5, accuracy: 0.1)
      XCTAssertLessThanOrEqual(samples.map { 2 * $0.pitch + $0.diameter }.max() ?? 0, 61)
      for dot in 0..<3 {
        let values = samples.map { $0.fill(of: dot) }
        XCTAssertTrue(zip(values, values.dropFirst()).allSatisfy { $0 <= $1 })
      }
      let final = samples.dropFirst(Int(ceil((release - 0.22) * Double(rate))))
      XCTAssertTrue(zip(final, final.dropFirst()).allSatisfy { $0.diameter >= $1.diameter && $0.opacity >= $1.opacity })
      XCTAssertEqual(final.last?.opacity, 0)
    }
  }

  func testTabletInstrumentalCueRespectsShortGapsAndReducedMotion() {
    for duration in [0.05, 0.4, 2, 9.5, 27.395] {
      let samples = (0...120).map { frame in
        TabletInstrumentalProgress(start: 2, end: duration + 2, position: 2 + duration * Double(frame) / 120, motion: false)
      }
      XCTAssertTrue(samples.allSatisfy { $0.scale == 1 && $0.pitch == 23.125 })
      XCTAssertEqual(samples.first?.opacity, 0)
      XCTAssertEqual(samples.last?.opacity, 0)
      XCTAssertTrue(samples.allSatisfy { $0.intensity(of: 0) >= $0.intensity(of: 1) && $0.intensity(of: 1) >= $0.intensity(of: 2) })
    }
    let before = TabletInstrumentalProgress(start: 1, end: 9, position: 0, motion: true)
    XCTAssertEqual(before.opacity, 0)
  }

  func testTabletIntroductionsShowDimDotsAtRestAndIgnoreInvalidIntervals() {
    let introduction = TabletInstrumentalProgress(start: 0, end: 9, position: 0, motion: false)
    XCTAssertEqual(introduction.opacity, 1)
    XCTAssertEqual((0..<3).map(introduction.fill), [0, 0, 0])
    let invalid = TabletInstrumentalProgress(start: 9, end: 9, position: 9, motion: true)
    XCTAssertEqual(invalid.opacity, 0)
    XCTAssertEqual(invalid.scale, 1)
  }

  func testTabletIntroducesTheFirstPhraseWithoutActivatingItsWordsEarly() {
    let lines = [
      LyricLine(time: 0, text: "", words: []),
      LyricLine(time: 8, text: "First", words: [.init(start: 8, end: 9, text: "First")]),
    ]
    let sampler = LyricPresentationSampler(forTablet: true)
    XCTAssertEqual(sampler.sample(lines: lines, position: 7.6).focus, 0)
    let preview = sampler.sample(lines: lines, position: 7.7)
    XCTAssertEqual(preview.focus, 1)
    XCTAssertEqual(preview.activeRows, [0])
    XCTAssertEqual(sampler.sample(lines: lines, position: 8).activeRows, [1])
    XCTAssertEqual(LyricTiming.presentationFocus(lines, position: 7.7), 0)
  }

  func testTabletReadingLineMakesOneSmallReturnAfterABreath() {
    let fast = TabletLyricHandoff.renderDuration(0.55, travel: 145, vocalGap: 0)
    let slow = TabletLyricHandoff.renderDuration(0.55, travel: 145, vocalGap: 1)
    XCTAssertGreaterThan(slow, fast)
    for fps in [60, 120] {
      for duration in [fast, slow] {
        let motion = TabletLyricHandoff(focus: 3, duration: duration, travel: 145)
        let positions = (0...Int(ceil(duration * Double(fps)))).map { frame -> Double in
          let time = Double(frame) / Double(fps)
          return 145 * (1 - motion.progress(at: time)) + motion.offsets(at: time).offset(at: 3)
        }
        let overshoot = -(positions.min() ?? 0)
        XCTAssertGreaterThan(overshoot, duration == slow ? 2.5 : 0.15)
        XCTAssertLessThan(overshoot, duration == slow ? 3.15 : 1.35)
        XCTAssertEqual(positions.last, 0)
        XCTAssertEqual(zip(positions, positions.dropFirst()).filter { $0 >= 0 && $1 < 0 }.count, 1)
      }
    }
  }

  func testTabletHandoffRelaysMovementBetweenWholePhrases() {
    let handoff = TabletLyricHandoff(focus: 3, duration: 0.60, travel: 180)
    XCTAssertEqual(handoff.stagger, 0.05, accuracy: 0.0001)
    let offsets = handoff.offsets(at: 0.125)
    XCTAssertEqual(offsets.offset(at: 2), 0)
    XCTAssertGreaterThan(offsets.offset(at: 3), 0)
    XCTAssertGreaterThan(offsets.offset(at: 4), offsets.offset(at: 3))
    XCTAssertGreaterThan(offsets.offset(at: 5), offsets.offset(at: 4))
    XCTAssertEqual(offsets.offset(at: 5), offsets.offset(at: 6))
    XCTAssertEqual(handoff.progress(at: 0.60), 1)
    XCTAssertTrue(handoff.offsets(at: 0.60).segments.isEmpty)
    for row in 2...5 {
      let positions = (0...60).map { tick in
        let t = Double(tick) / 100
        return -180 * handoff.progress(at: t) + handoff.offsets(at: t).offset(at: row)
      }
      XCTAssertGreaterThanOrEqual(positions.min() ?? 0, -181)
      XCTAssertEqual(positions.last, -180)
    }
  }

  func testTabletHandoffCoordinatesDepthWithTheMotionOfEachPhrase() {
    let handoff = TabletLyricHandoff(focus: 3, duration: 0.60, travel: 180, phraseTimed: true)
    let sung = TabletLyricRowAppearance(depth: .init(rowsFromFocus: 0, active: true,
      browsing: false, synced: true, allowsBlur: true, phraseTimed: true), active: true)
    let retiring = TabletLyricRowAppearance(depth: .init(rowsFromFocus: -1, active: false,
      browsing: false, synced: true, allowsBlur: true, phraseTimed: true), active: false)
    let upcoming = TabletLyricRowAppearance(depth: .init(rowsFromFocus: 1, active: false,
      browsing: false, synced: true, allowsBlur: true, phraseTimed: true), active: false)
    let start = handoff.appearanceProgress(at: 0, row: 3)
    let time = 0.09
    let outgoingProgress = handoff.appearanceProgress(at: time, row: 2)
    let arrivingProgress = handoff.appearanceProgress(at: time, row: 3)
    let followingProgress = handoff.appearanceProgress(at: time, row: 4)
    let departure = sung.blended(toward: retiring, progress: outgoingProgress)
    let arrival = upcoming.blended(toward: sung, progress: arrivingProgress)
    XCTAssertEqual(upcoming.blended(toward: sung, progress: start), upcoming)
    XCTAssertEqual(outgoingProgress.contrast, arrivingProgress.contrast)
    XCTAssertEqual(outgoingProgress.blur, arrivingProgress.blur)
    XCTAssertEqual(departure.haloEmphasis, 0)
    XCTAssertEqual(arrivingProgress.blur, arrivingProgress.contrast)
    XCTAssertGreaterThan(arrivingProgress.contrast, followingProgress.contrast)
    XCTAssertGreaterThan(departure.blurRadius, 0)
    XCTAssertLessThan(departure.blurRadius, retiring.blurRadius)
    XCTAssertLessThan(arrival.blurRadius, upcoming.blurRadius)
    XCTAssertGreaterThan(arrival.vocalEmphasis, 0)
    XCTAssertLessThan(arrival.vocalEmphasis, 1)
    let opticalArrival = 0.12
    XCTAssertEqual(handoff.appearanceProgress(at: opticalArrival, row: 3).contrast, 1, accuracy: 0.001)
    let travel = handoff.travel * handoff.progress(at: opticalArrival) - handoff.offsets(at: opticalArrival).offset(at: 3)
    XCTAssertLessThan(travel, handoff.travel / 4)
    XCTAssertEqual(upcoming.blended(toward: sung,
      progress: handoff.appearanceProgress(at: handoff.duration, row: 3)), sung)
    let positions = (0...60).map { tick in
      let t = Double(tick) / 100
      return -handoff.travel * handoff.progress(at: t) + handoff.offsets(at: t).offset(at: 3)
    }
    XCTAssertGreaterThanOrEqual(positions.min() ?? 0, -181)
    XCTAssertEqual(positions.last, -180)
  }

  func testTabletHandoffSpacingOpensThenSettlesAroundTheIncomingPhrase() {
    for (phraseTimed, travel, duration, expectedGap) in [(true, 210.0, 0.74, 43.0), (false, 173.0, 0.59, 45.0)] {
      let handoff = TabletLyricHandoff(focus: 3, duration: duration, travel: travel, phraseTimed: phraseTimed)
      let separation = (0...240).map { frame in
        let time = duration * Double(frame) / 240
        let offsets = handoff.offsets(at: time)
        return offsets.offset(at: 4) - offsets.offset(at: 3)
      }
      let peak = separation.max() ?? 0
      XCTAssertEqual(separation.first, 0)
      XCTAssertEqual(separation.last, 0)
      XCTAssertEqual(peak, expectedGap, accuracy: 10)
      XCTAssertTrue(separation.suffix(48).allSatisfy { abs($0) < peak / 3 })
    }
  }

  func testTabletWordHandoffDimsTheOutgoingLineBeforeAddingBlur() {
    let handoff = TabletLyricHandoff(focus: 7, duration: 0.44, travel: 140)
    let early = handoff.appearanceProgress(at: handoff.stagger, row: 7)
    XCTAssertGreaterThan(early.blur, early.contrast)
    XCTAssertGreaterThan(handoff.appearanceProgress(at: handoff.stagger, row: 6).blur, 0.5)
    let outgoing = handoff.appearanceProgress(at: 0.09, row: 6)
    let incoming = handoff.appearanceProgress(at: 0.09, row: 7)
    XCTAssertGreaterThan(outgoing.contrast, outgoing.blur)
    XCTAssertGreaterThan(incoming.blur, outgoing.blur)
    XCTAssertEqual(incoming.blur, 1, accuracy: 0.001)
    XCTAssertEqual(handoff.appearanceProgress(at: handoff.duration, row: 6), .complete)
  }

  func testTabletHandoffPreservesVisibleOffsetsWhenRetargeted() {
    let first = TabletLyricHandoff(focus: 3, duration: 0.55, travel: 170)
    let prior = first.offsets(at: 0.14)
    let next = TabletLyricHandoff(focus: 4, duration: 0.145, travel: 120,
      initialVelocity: first.velocity(at: 0.14), previousOffsets: prior)
    XCTAssertLessThan(next.stagger * 2, next.duration)
    for row in 0...8 {
      XCTAssertEqual(next.offsets(at: 0).offset(at: row), prior.offset(at: row), accuracy: 0.001)
      XCTAssertEqual(next.offsets(at: next.duration).offset(at: row), 0)
    }
  }

  func testTabletRapidCuesDoNotCompressALongScrollIntoAFewFrames() {
    let travel = 180.0
    let duration = TabletLyricHandoff.renderDuration(0.065, travel: travel)
    let handoff = TabletLyricHandoff(focus: 4, duration: duration, travel: travel)
    let positions = (0...60).map { tick in handoff.progress(at: Double(tick) / 60) * travel }
    let steps = zip(positions, positions.dropFirst()).map { $1 - $0 }
    XCTAssertGreaterThan(duration, 0.25)
    XCTAssertLessThan(steps.max() ?? .infinity, 35)
    XCTAssertEqual(positions.last, travel)
    for row in 4...6 {
      let positions = (0...60).map { tick in
        let t = Double(tick) * duration / 60
        return -travel * handoff.progress(at: t) + handoff.offsets(at: t).offset(at: row)
      }
      XCTAssertTrue(zip(positions, positions.dropFirst()).allSatisfy { $0 >= $1 - 0.001 })
    }
    XCTAssertGreaterThan(TabletLyricHandoff.renderDuration(0.59, travel: travel, phraseTimed: true), 0.59)
  }

  func testTabletSyllablesRespectTheirOwnIntervalsAndDisplayedAccents() {
    let word = LyricWord(start: 1, end: 3, text: "éclat", syllables: [
      .init(start: 1, end: 1.5, startCharacter: 0, endCharacter: 1),
      .init(start: 2, end: 3, startCharacter: 1, endCharacter: 5),
    ])
    let segments = LyricTiming.tabletDisplaySegments(of: word, displayedText: "Éclat")
    XCTAssertEqual(segments.map(\.text), ["É", "clat"])
    XCTAssertEqual(segments.map { $0.progress(at: 1.75) }, [1, 0])
    XCTAssertEqual(segments.map { $0.progress(at: 2.5) }, [1, 0.5])
  }

  func testTabletDoesNotSplitAGraphemeWhenProviderOffsetsAreMisaligned() {
    let text = "e\u{301}\u{323}a"
    let word = LyricWord(start: 1, end: 3, text: text, syllables: [
      .init(start: 1, end: 2, startCharacter: 0, endCharacter: 2),
      .init(start: 2, end: 3, startCharacter: 2, endCharacter: text.utf16.count),
    ])
    let segments = LyricTiming.tabletDisplaySegments(of: word, displayedText: text)
    XCTAssertEqual(segments.map(\.text), [text])
    XCTAssertEqual(segments.first?.end, 3)
  }

  func testTabletSweepJoinsConsecutiveCuesWithoutCrossingPausesOrParallelVoices() {
    let first = LyricWord(start: 1, end: 2, text: "first")
    XCTAssertTrue(LyricTiming.tabletSweepJoins(first, .init(start: 2, end: 2.4, text: "joins")))
    XCTAssertTrue(LyricTiming.tabletSweepJoins(first, .init(start: 2.01, end: 2.4, text: "joins")))
    XCTAssertFalse(LyricTiming.tabletSweepJoins(first, .init(start: 2.17, end: 3, text: "pause")))
    XCTAssertFalse(LyricTiming.tabletSweepJoins(first, .init(start: 1.7, end: 2.3, text: "overlap")))
  }

  func testTabletHeldSyllableSweepsFasterAtFirstAndFinishesAtItsCueBoundary() {
    let quick = LyricWord(start: 0, end: 0.3, text: "quick")
    let held = LyricWord(start: 1, end: 2.5, text: "held")
    XCTAssertEqual(LyricTiming.tabletSweepProgress(quick, at: 0.15), 0.5)
    let samples = (0...60).map { frame in
      LyricTiming.tabletSweepProgress(held, at: held.start + (held.end - held.start) * Double(frame) / 60)
    }
    XCTAssertEqual(samples.first, 0)
    XCTAssertEqual(samples.last, 1)
    XCTAssertGreaterThan(samples[30], 0.5)
    XCTAssertTrue(zip(samples, samples.dropFirst()).allSatisfy { $0 < $1 })
    XCTAssertGreaterThan(samples[15] - samples[5], samples[55] - samples[45])
    XCTAssertEqual(LyricTiming.tabletSweepProgress(held, at: 2.6), 1)
  }

  func testTabletHeldLightBuildsOnceAndFadesWithoutReigniting() throws {
    for duration in [1.3, 1.8, 2.257, 3.5] {
      let span = try XCTUnwrap(TabletLyricGlowSpan(segments: [LyricWord(start: 0, end: duration, text: "oh")]))
      for extra in [0.2, 0.541, 1.5] {
        let lineEnd = duration + extra
        var previous = 0.0
        for frame in 0...360 {
          let time = duration * Double(frame) / 360
          let current = span.renderedOpacity(at: time, lineEnd: lineEnd)
          XCTAssertGreaterThanOrEqual(current, previous - 1e-10)
          previous = current
        }
        for frame in 1...120 {
          let current = span.renderedOpacity(at: duration + Double(frame) / 120, lineEnd: lineEnd)
          XCTAssertLessThanOrEqual(current, previous + 1e-10)
          previous = current
        }
        XCTAssertEqual(previous, 0)
      }
    }
  }

  func testTabletHeldVowelGainsLightOnlyWhileTheLineContinues() throws {
    let span = try XCTUnwrap(TabletLyricGlowSpan(segments: [LyricWord(start: 2, end: 4, text: "oh")]))
    XCTAssertGreaterThan(span.renderedOpacity(at: 3, lineEnd: 6), span.opacity(at: 3))
    for tick in 0...600 {
      let time = Double(tick) / 120
      XCTAssertEqual(span.renderedOpacity(at: time, lineEnd: 4), span.opacity(at: time))
      XCTAssertLessThanOrEqual(span.renderedOpacity(at: time, lineEnd: 6) * 1.65, 1)
    }
    XCTAssertEqual(span.renderedOpacity(at: 5, lineEnd: 6), 0)
  }

  func testTabletHaloBuildsOnTheHeldNoteThenFadesIndependentlyOfTheWhiteFill() throws {
    let quick = LyricWord(start: 2, end: 2.4, text: "go")
    let held = LyricWord(start: 4, end: 5.4, text: "on")
    XCTAssertNil(TabletLyricGlowSpan(segments: [quick]))
    let glow = try XCTUnwrap(TabletLyricGlowSpan(segments: [held]))
    XCTAssertEqual(glow.opacity(at: 3.8), 0)
    XCTAssertGreaterThan(glow.opacity(at: 5.7), 0)
    XCTAssertEqual(glow.opacity(at: 6.7), 0)
    let attack = glow.opacity(at: 4.08)
    let sustained = glow.opacity(at: 5.4)
    let release = glow.opacity(at: 5.48)
    XCTAssertGreaterThan(attack, 0)
    XCTAssertGreaterThan(release, 0)
    XCTAssertGreaterThan(sustained, attack)
    XCTAssertGreaterThan(sustained, release)
    XCTAssertLessThanOrEqual(sustained, 0.4)
  }

  func testTabletHaloDoesNotRestartAtTheNextSyllableOfAHeldWord() throws {
    let word = LyricWord(start: 35.729, end: 37.394, text: "maybe", syllables: [
      .init(start: 35.729, end: 36.489, startCharacter: 0, endCharacter: 3),
      .init(start: 36.489, end: 37.394, startCharacter: 3, endCharacter: 5),
    ])
    let cues = LyricTiming.tabletDisplaySegments(of: word, displayedText: word.text)
    let glow = try XCTUnwrap(TabletLyricGlowSpan(segments: cues))
    let before = glow.opacity(at: 36.484)
    let after = glow.opacity(at: 36.494)
    XCTAssertGreaterThan(before, 0.15)
    XCTAssertEqual(after, before, accuracy: 0.01)
    XCTAssertGreaterThan(glow.opacity(at: 37.48), 0)
  }

  func testTabletHaloContinuesToBuildThroughAFullHeldWord() throws {
    let word = LyricWord(start: 58.916, end: 60.964, text: "gone")
    let glow = try XCTUnwrap(TabletLyricGlowSpan(segments: [word]))
    XCTAssertEqual(glow.opacity(at: word.start), 0)
    XCTAssertLessThan(glow.opacity(at: 59.55), glow.opacity(at: 60.36))
    XCTAssertLessThan(glow.opacity(at: 60.36), glow.opacity(at: word.end))
    XCTAssertGreaterThan(glow.opacity(at: word.end + 0.26), 0.15)
    XCTAssertGreaterThan(glow.opacity(at: word.end + 0.32), 0.30)
    XCTAssertGreaterThan(glow.opacity(at: word.end + 0.62), 0)
    XCTAssertEqual(glow.opacity(at: word.end + 0.47), glow.strength * 0.5, accuracy: 0.001)
    XCTAssertEqual(glow.opacity(at: word.end + 0.95), 0)
  }

  func testTabletHeldGlyphsRiseInReadingOrderThenSettle() throws {
    let span = try XCTUnwrap(TabletLyricGlowSpan(segments: [.init(start: 2, end: 4.26, text: "ooh")]))
    let fractions = [0.15, 0.5, 0.85]
    let rising = fractions.map { LyricTiming.tabletGlyphLift(span: span, at: 2.95, fraction: $0) }
    XCTAssertGreaterThan(rising[0], rising[1])
    XCTAssertGreaterThan(rising[1], rising[2])
    let falling = fractions.map { LyricTiming.tabletGlyphLift(span: span, at: 4.35, fraction: $0) }
    XCTAssertLessThan(falling[0], falling[1])
    XCTAssertLessThan(falling[1], falling[2])
    for fraction in fractions {
      XCTAssertEqual(LyricTiming.tabletGlyphLift(span: span, at: span.start, fraction: fraction), 0)
      XCTAssertEqual(LyricTiming.tabletGlyphLift(span: span, at: span.end + span.releaseDuration, fraction: fraction), 0, accuracy: 0.0001)
    }
  }

  func testTabletStationaryHaloDecaysSmoothlyAtBothRefreshRates() throws {
    let span = try XCTUnwrap(TabletLyricGlowSpan(segments: [.init(start: 2, end: 4, text: "ooh")]))
    for fps in [60, 120] {
      var last = span.strength
      for frame in 1...2 * fps {
        let opacity = span.opacity(at: span.end + Double(frame) / Double(fps))
        XCTAssertTrue((0...last).contains(opacity))
        XCTAssertLessThan(last - opacity, 0.80 / Double(fps))
        last = opacity
      }
      XCTAssertEqual(last, 0)
    }
  }

  func testTabletHaloLosesItsEmphasisAsTheNextPhraseStarts() {
    let handoff = TabletLyricHandoff(focus: 12, duration: 0.4, travel: 150)
    let outgoing = handoff.appearanceProgress(at: 1.0 / 60, row: 11)
    let incoming = handoff.appearanceProgress(at: 1.0 / 60, row: 12)
    XCTAssertGreaterThan(outgoing.halo, 0.9)
    XCTAssertGreaterThan(outgoing.contrast, 0.4)
    XCTAssertEqual(incoming.halo, incoming.contrast)
    XCTAssertEqual(handoff.appearanceProgress(at: 1.0 / 30, row: 11).halo, 1)
  }

  func testTabletVocalReleaseWaitsForEachVoicesLastSyllable() {
    XCTAssertEqual(LyricTiming.tabletVocalRelease(at: 2.0, after: 2.0), 1)
    XCTAssertEqual(LyricTiming.tabletVocalRelease(at: 2.11, after: 2.0), 0.5, accuracy: 0.0001)
    XCTAssertEqual(LyricTiming.tabletVocalRelease(at: 2.11, after: 2.4), 1)
    XCTAssertEqual(LyricTiming.tabletVocalRelease(at: 2.25, after: 2.0), 0)
    XCTAssertEqual(LyricTiming.tabletVocalRelease(at: 2.25, after: 2.4), 1)
  }

  func testTabletSyllableLiftReturnsToTheBaselineAndDoesNotRequireAGlow() {
    let quick = LyricWord(start: 2, end: 2.25, text: "go")
    let medium = LyricWord(start: 3, end: 3.5, text: "with")
    let held = LyricWord(start: 4, end: 6, text: "me")
    XCTAssertEqual(LyricTiming.tabletSyllableLift(quick, at: 2.1), 0)
    XCTAssertGreaterThan(LyricTiming.tabletSyllableLift(medium, at: 3.25), 0)
    XCTAssertNil(TabletLyricGlowSpan(segments: [medium]))
    XCTAssertEqual(LyricTiming.tabletSyllableLift(held, at: 4), 0)
    XCTAssertGreaterThan(LyricTiming.tabletSyllableLift(held, at: 5), LyricTiming.tabletSyllableLift(held, at: 5.95))
    XCTAssertEqual(LyricTiming.tabletSyllableLift(held, at: 6), 0)
  }

  func testScrollRunUpUsesAndroidBoundsAndVocalEnd() {
    let lines = [
      LyricLine(time: 2, text: "First", sungUntil: 3.6),
      LyricLine(time: 4, text: "Second", sungUntil: 6),
      LyricLine(time: 6.1, text: "Third", sungUntil: 6.5),
      LyricLine(time: 10, text: "Fourth"),
    ]
    XCTAssertEqual(LyricTiming.scrollLead(lines, position: 0), 0.35)
    XCTAssertEqual(LyricTiming.scrollLead(lines, position: 3), 0.4, accuracy: 0.0001)
    XCTAssertEqual(LyricTiming.scrollLead(lines, position: 5), 0.35)
    XCTAssertEqual(LyricTiming.scrollLead(lines, position: 7), 0.5)
    XCTAssertEqual(LyricTiming.scrollLead(lines, position: 20), 0.35)
  }

  func testInstrumentalDotsMatchTheRecordedFillAndBreathing() {
    let beginning = InstrumentalLyricMotion.sample(position: 5.65, start: 0, end: 14.2)
    XCTAssertEqual(beginning.scale, 1.086, accuracy: 0.006)
    XCTAssertEqual(beginning.dotOpacities[0], 1)
    XCTAssertEqual(beginning.dotOpacities[1], 0.186, accuracy: 0.006)
    XCTAssertEqual(beginning.dotOpacities[2], 0.1)
    let thirdStarts = InstrumentalLyricMotion.sample(position: 9.075, start: 0, end: 14.2)
    XCTAssertEqual(thirdStarts.dotOpacities[1], 1)
    XCTAssertEqual(thirdStarts.dotOpacities[2], 0.1, accuracy: 0.003)
    let oneCycle = InstrumentalLyricMotion.sample(position: 5.65 + 4.095, start: 0, end: 14.2)
    XCTAssertEqual(oneCycle.scale, beginning.scale, accuracy: 0.0001)
  }

  func testInstrumentalDotsLeaveBeforeTheIncomingVocal() {
    let swollen = InstrumentalLyricMotion.sample(position: 13.65, start: 0, end: 14.2)
    let departing = InstrumentalLyricMotion.sample(position: 13.98, start: 0, end: 14.2)
    let gone = InstrumentalLyricMotion.sample(position: 14.11, start: 0, end: 14.2)
    XCTAssertEqual(swollen.scale, 1.16, accuracy: 0.001)
    XCTAssertEqual(swollen.opacity, 1)
    XCTAssertLessThan(departing.scale, swollen.scale)
    XCTAssertEqual(departing.opacity, 0.706, accuracy: 0.002)
    XCTAssertEqual(gone.opacity, 0)
    let reduced = InstrumentalLyricMotion.sample(
      position: 13.98, start: 0, end: 14.2, reduceMotion: true)
    XCTAssertEqual(reduced.scale, 1)
    XCTAssertEqual(reduced.opacity, departing.opacity)
    XCTAssertEqual(reduced.dotOpacities, departing.dotOpacities)
  }
}
