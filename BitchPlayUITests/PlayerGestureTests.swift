import XCTest
import UIKit

final class PlayerGestureTests: XCTestCase {
  @MainActor
  func testTabletSearchSurvivesPlaybackNavigationRotationAndRepeatedEditing() {
    continueAfterFailure = false
    XCUIDevice.shared.orientation = .landscapeLeft
    let app = XCUIApplication()
    app.launchArguments = ["--ui-test-player", "--ui-test-transport-local", "--ui-test-muted",
      "--ui-test-search-transition", "--ui-test-search-echo-query", "--ui-test-search-input-log", "-AppleLanguages", "(en)"]
    app.launch()
    let close = app.buttons["Close player"]
    XCTAssertTrue(close.waitForExistence(timeout: 15))
    close.tap()
    for pass in 0..<16 {
      if pass > 0 && pass.isMultiple(of: 4) {
        XCUIDevice.shared.orientation = .portrait
        XCUIDevice.shared.orientation = .landscapeLeft
      }
      let search = app.cells["magnifyingglass"].firstMatch
      XCTAssertTrue(search.waitForExistence(timeout: 5))
      let tabFrame = search.frame
      app.coordinate(withNormalizedOffset: .zero).withOffset(
        CGVector(dx: tabFrame.midX, dy: tabFrame.midY)).tap()
      let field = app.searchFields["nativeSearchField"]
      XCTAssertTrue(field.waitForExistence(timeout: 5))
      let fieldFrame = field.frame
      app.coordinate(withNormalizedOffset: .zero).withOffset(
        CGVector(dx: fieldFrame.midX, dy: fieldFrame.midY)).tap()
      let clear = field.buttons["Clear text"]
      if clear.exists { clear.tap() }
      XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
      let query = "Recording \(pass)"
      field.typeText(query + "\n")
      let result = app.buttons.matching(NSPredicate(format: "identifier == %@ AND label CONTAINS %@",
        "searchSong-search-transition-track", query)).firstMatch
      XCTAssertTrue(result.waitForExistence(timeout: 10))
      let fullQuery = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", query), object: field)
      XCTAssertEqual(XCTWaiter.wait(for: [fullQuery], timeout: 5), .completed)
      if pass.isMultiple(of: 2) {
        let mini = app.descendants(matching: .any).matching(identifier: "miniPlayer").firstMatch
        XCTAssertTrue(mini.waitForExistence(timeout: 5))
        print("TABLET_MINI_FRAME pass=\(pass) frame=\(mini.frame)")
        let title = mini.staticTexts["First local track"].firstMatch
        if title.exists { title.tap() }
        else { mini.coordinate(withNormalizedOffset: CGVector(dx: 0.60, dy: 0.5)).tap() }
        XCTAssertTrue(close.waitForExistence(timeout: 5))
        app.buttons["playerQueue"].tap()
        close.tap()
        XCTAssertTrue(close.waitForNonExistence(timeout: 5))
      }
      app.cells["house"].firstMatch.tap()
      if pass.isMultiple(of: 3) {
        XCUIDevice.shared.press(.home)
        let background = app.state == .runningBackgroundSuspended
          || app.wait(for: .runningBackground, timeout: 10)
          || app.wait(for: .runningBackgroundSuspended, timeout: 1)
        print("TABLET_BACKGROUND pass=\(pass) state=\(app.state.rawValue)")
        XCTAssertTrue(background, "Observed application state: \(app.state.rawValue)")
        app.activate()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 10))
      }
      XCTAssertEqual(app.state, .runningForeground)
      print("TABLET_NATIVE_SEARCH_STRESS pass=\(pass) responsive=true")
    }
    let capture = XCTAttachment(screenshot: app.screenshot())
    capture.name = "iPad remains responsive after sixteen mixed playback and search cycles"
    capture.lifetime = .keepAlways
    add(capture)
  }

  @MainActor
  func testTabletMiniPlayerEmptySpaceOpensWithoutHijackingTransport() {
    XCUIDevice.shared.orientation = .landscapeLeft
    let app = XCUIApplication()
    app.launchArguments = ["--ui-test-player", "--ui-test-transport-local", "--ui-test-muted", "-AppleLanguages", "(en)"]
    app.launch()
    let close = app.buttons["Close player"]
    XCTAssertTrue(close.waitForExistence(timeout: 15))
    close.tap()
    XCTAssertTrue(close.waitForNonExistence(timeout: 5))
    let mini = app.descendants(matching: .any).matching(identifier: "miniPlayer").firstMatch
    XCTAssertTrue(mini.waitForExistence(timeout: 5))
    app.buttons["miniTransportToggle"].tap()
    XCTAssertFalse(close.exists)
    app.buttons["miniNext"].tap()
    XCTAssertFalse(close.exists)
    mini.coordinate(withNormalizedOffset: CGVector(dx: 0.60, dy: 0.5)).tap()
    XCTAssertTrue(close.waitForExistence(timeout: 5))
    let capture = XCTAttachment(screenshot: app.screenshot())
    capture.name = "iPad mini player opens from the empty title area"
    capture.lifetime = .keepAlways
    add(capture)
  }

  @MainActor
  func testTabletRecentSongSelectionKeepsSearchAndStartsTheSelectedSong() {
    XCUIDevice.shared.orientation = .landscapeLeft
    let app = XCUIApplication()
    app.launchArguments = ["--ui-test-local-library", "--ui-test-search-input-log", "--ui-test-muted", "-AppleLanguages", "(en)"]
    app.launch()
    let searchTab = app.cells["magnifyingglass"].firstMatch
    XCTAssertTrue(searchTab.waitForExistence(timeout: 10))
    searchTab.tap()
    let field = app.searchFields["Artists, songs, lyrics and more"]
    XCTAssertTrue(field.waitForExistence(timeout: 5))
    field.tap()
    let scope = app.segmentedControls.containing(.button, identifier: "Library").firstMatch
    XCTAssertTrue(scope.waitForExistence(timeout: 5))
    scope.buttons["Library"].tap()
    XCTAssertTrue(scope.buttons["Library"].isSelected)
    field.tap()
    field.typeText("First")
    let first = app.buttons["searchSong-local-audit-one"]
    XCTAssertTrue(first.waitForExistence(timeout: 5))
    first.tap()
    XCTAssertTrue(app.buttons["miniNext"].waitForExistence(timeout: 5))
    field.tap()
    field.buttons["Clear text"].tap()
    field.tap()
    field.typeText("Second")
    let second = app.buttons["searchSong-local-audit-two"]
    XCTAssertTrue(second.waitForExistence(timeout: 5))
    second.tap()
    field.tap()
    field.buttons["Clear text"].tap()
    XCTAssertTrue(app.staticTexts["Recent searches"].waitForExistence(timeout: 5))
    XCTAssertTrue(first.waitForExistence(timeout: 5))
    first.tap()
    XCTAssertTrue(field.waitForExistence(timeout: 5))
    XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5))
    let selected = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value != ''"), object: first)
    XCTAssertEqual(XCTWaiter.wait(for: [selected], timeout: 5), .completed)
    XCTAssertEqual(second.value as? String, "")
    let capture = XCTAttachment(screenshot: app.screenshot())
    capture.name = "iPad native search scopes and recent song grid after playback selection"
    capture.lifetime = .keepAlways
    add(capture)
  }

  @MainActor
  func testTabletBlindingLightsLiveHandoffsRetainParagraphPosition() {
    verifyTabletLiveHandoffs(query: "Blinding Lights The Weeknd", artist: "The Weeknd", position: 59, provider: "BINI_LYRICS")
  }

  @MainActor
  func testTabletPhraseTimedLiveHandoffsRetainParagraphPosition() {
    verifyTabletLiveHandoffs(query: "H4UNT Baldgirl", artist: "Baldgirl", position: 21, provider: "LRCLIB")
  }

  @MainActor
  func testTabletPrettyDistractionLivePhraseReference() {
    verifyTabletLiveHandoffs(query: "Pretty Distraction SkyDxddy", artist: "SkyDxddy", position: 8, provider: "BINI_LYRICS")
  }

  @MainActor
  func testTabletPrettyDistractionStartsFromSearch() {
    XCUIDevice.shared.orientation = .portrait
    let app = XCUIApplication()
    app.launchArguments = ["--ui-test-muted", "--ui-test-isolated-settings", "-AppleLanguages", "(en)"]
    app.launch()

    let search = app.cells["magnifyingglass"].firstMatch
    guard search.waitForExistence(timeout: 12) else { XCTFail("Missing Search in the tablet navigation"); return }
    search.tap()
    let field = app.searchFields["Artists, songs, lyrics and more"]
    guard field.waitForExistence(timeout: 10) else { XCTFail("Search did not open"); return }
    field.tap()
    field.typeText("Pretty Distraction SkyDxddy\n")
    let filter = app.buttons["searchFilter-Songs"]
    guard filter.waitForExistence(timeout: 20) else { XCTFail("Missing song filter"); return }
    filter.tap()
    let song = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@ AND label CONTAINS[cd] %@",
      "searchSong-", "Pretty Distraction")).firstMatch
    guard song.waitForExistence(timeout: 30) else { XCTFail("Pretty Distraction is absent from Search"); return }
    print("PRETTY_SEARCH_SELECTION \(song.identifier)")
    song.tap()

    let mini = app.otherElements["miniPlayer"].firstMatch
    guard mini.waitForExistence(timeout: 10) else { XCTFail("Selection did not show the mini player"); return }
    mini.coordinate(withNormalizedOffset: CGVector(dx: 0.35, dy: 0.5)).tap()
    let transport = app.buttons["playerTransportToggle"]
    let slider = app.sliders["Playback position"]
    guard slider.waitForExistence(timeout: 20) else { XCTFail("The player did not open"); return }
    let playing = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == 'Pause'"), object: transport)
    guard XCTWaiter.wait(for: [playing], timeout: 45) == .completed else {
      XCTFail("Playback did not start after selecting Pretty Distraction")
      return
    }
    guard let firstValue = slider.value as? String,
      let firstPercent = Int(firstValue.prefix(while: { $0.isNumber })) else {
      XCTFail("Missing playback position after the track started")
      return
    }
    let advancing = NSPredicate { _, _ in
      guard transport.label == "Pause", let value = slider.value as? String,
        let percent = Int(value.prefix(while: { $0.isNumber })) else { return false }
      return percent > firstPercent
    }
    XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: advancing, object: nil)],
      timeout: 15), .completed, "Playback stayed at \(firstValue) after selecting Pretty Distraction")
  }

  @MainActor
  private func verifyTabletLiveHandoffs(query: String, artist: String, position: Int, provider: String) {
    XCUIDevice.shared.orientation = .landscapeLeft
    let app = XCUIApplication()
    app.launchArguments = ["--ui-test-player", "--ui-test-muted", "--ui-test-lyrics",
      "--ui-test-reference-replay", "--ui-test-track-query=" + query,
      "--ui-test-track-artist=" + artist, "--ui-test-position=" + String(position),
      "--ui-test-lyrics-provider=" + provider,
      "-AppleLanguages", "(en)"]
    app.launch()
    let transport = app.buttons["playerTransportToggle"]
    guard transport.waitForExistence(timeout: 45) else { XCTFail("Reader did not open"); return }
    let playing = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == 'Pause'"), object: transport)
    guard XCTWaiter.wait(for: [playing], timeout: 30) == .completed else { XCTFail("Playback did not start"); return }
    let activeRows = app.descendants(matching: .any).matching(NSPredicate(
      format: "identifier BEGINSWITH 'lyricRow-' AND value == 'Current lyric'"))
    guard activeRows.firstMatch.waitForExistence(timeout: 15) else { XCTFail("Current phrase did not load"); return }
    print("APP_LIVE_LYRICS_REFERENCE_READY")
    RunLoop.current.run(until: Date().addingTimeInterval(2))
    let replaying = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == 'Pause'"), object: transport)
    guard XCTWaiter.wait(for: [replaying], timeout: 30) == .completed else { XCTFail("Reference replay did not start"); return }
    let viewport = app.scrollViews["lyricsViewport"]
    guard let initial = activeRows.allElementsBoundByIndex.last else { XCTFail("Missing active phrase"); return }
    var previous = initial.identifier
    for transition in 0..<3 {
      let previousID = previous
      let deadline = Date().addingTimeInterval(15)
      var observed: (String, CGRect)?
      repeat {
        if let latest = activeRows.allElementsBoundByIndex.last {
          let identifier = latest.identifier
          if identifier != previousID {
            let row = app.descendants(matching: .any).matching(identifier: identifier).firstMatch
            let frame = row.frame
            let visibleBand = lyricReadingBand(in: viewport.frame)
            if visibleBand.contains(frame.midY),
              activeRows.allElementsBoundByIndex.last?.identifier == identifier {
              observed = (identifier, frame)
              break
            }
          }
        }
        RunLoop.current.run(until: Date().addingTimeInterval(0.1))
      } while Date() < deadline
      guard let (identifier, frame) = observed else { XCTFail("Incoming phrase did not settle at its anchor"); return }
      XCTAssertTrue(frame.intersects(viewport.frame))
      XCTAssertEqual(transport.label, "Pause")
      print("TABLET_LIVE_HANDOFF query=\(query) transition=\(transition) from=\(previousID) row=\(identifier) y=\(frame.midY)")
      previous = identifier
    }
    transport.tap()
  }

  @MainActor
  func testTabletFreshPausedWordEntryAnchorsBeforePlayback() {
    XCUIDevice.shared.orientation = .landscapeLeft
    let app = XCUIApplication()
    app.launchArguments = ["--ui-test-player", "--ui-test-muted", "--ui-test-paused",
      "--ui-test-track-query=Blinding Lights The Weeknd", "--ui-test-track-artist=The Weeknd",
      "--ui-test-position=59", "-AppleLanguages", "(en)"]
    app.launch()
    let lyrics = app.buttons["playerLyrics"]
    guard lyrics.waitForExistence(timeout: 45) else { XCTFail("Reader did not open"); return }
    lyrics.tap()
    let active = app.descendants(matching: .any).matching(NSPredicate(
      format: "identifier BEGINSWITH 'lyricRow-' AND value == 'Current lyric'")).firstMatch
    guard active.waitForExistence(timeout: 30) else { XCTFail("Current phrase did not load"); return }
    let viewport = app.scrollViews["lyricsViewport"]
    let anchored = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
      self.lyricReadingBand(in: viewport.frame).contains(active.frame.midY)
    }, object: active)
    XCTAssertEqual(XCTWaiter.wait(for: [anchored], timeout: 5), .completed)
    let initialPosition = active.frame.midY
    RunLoop.current.run(until: Date().addingTimeInterval(0.65))
    XCTAssertEqual(active.frame.midY, initialPosition, accuracy: 3)
    XCTAssertEqual(app.buttons["playerTransportToggle"].label, "Play")
    let capture = XCTAttachment(screenshot: app.screenshot())
    capture.name = "Fresh paused Blinding Lights entry"
    capture.lifetime = .keepAlways
    add(capture)
  }

  @MainActor
  func testTabletCaptureWordAppearanceAtNativeReference() {
    measureTabletLyricsPanel(query: "Blinding Lights The Weeknd", artist: "The Weeknd",
      provider: "BINI_LYRICS", paused: true, position: 59, captureEntry: "word-paused-fixed")
  }

  @MainActor
  func testTabletRememberedLyricsSurviveThreePlayerReopenings() {
    XCUIDevice.shared.orientation = .landscapeLeft
    let app = XCUIApplication()
    app.launchArguments = ["--ui-test-player", "--ui-test-muted", "--ui-test-lyrics", "--ui-test-transport-local",
      "--ui-test-tablet-lyrics=words", "-AppleLanguages", "(en)"]
    app.launch()
    let viewport = app.scrollViews["lyricsViewport"]
    let position = app.sliders["Playback position"]
    let close = app.buttons["Close player"]
    guard viewport.waitForExistence(timeout: 20), position.waitForExistence(timeout: 10) else {
      XCTFail("Missing local reader")
      return
    }

    position.adjust(toNormalizedSliderPosition: 0.55)
    let selected = viewport.buttons.matching(NSPredicate(format: "value == 'Current lyric'")).firstMatch
    guard selected.waitForExistence(timeout: 5) else { XCTFail("Missing chosen phrase"); return }
    let current = viewport.buttons[selected.identifier]
    let readingPosition = current.frame.midY
    for _ in 0..<3 {
      close.tap()
      XCTAssertTrue(close.waitForNonExistence(timeout: 5))
      let mini = app.descendants(matching: .any).matching(identifier: "miniPlayer").firstMatch
      guard mini.waitForExistence(timeout: 5) else { XCTFail("Missing mini player"); return }
      mini.coordinate(withNormalizedOffset: CGVector(dx: 0.35, dy: 0.5)).tap()
      guard current.waitForExistence(timeout: 5) else { XCTFail("Remembered lyrics did not reopen"); return }
      XCTAssertEqual(current.value as? String, "Current lyric")
      XCTAssertEqual(current.frame.midY, readingPosition, accuracy: 3)
      XCTAssertEqual(app.buttons["playerTransportToggle"].label, "Play")
    }
  }

  @MainActor
  func testTabletRecordedPhraseEntryAppearance() {
    measureTabletLyricsPanel(query: "H4UNT Baldgirl", artist: "Baldgirl", provider: "LRCLIB", paused: true, position: 21)
  }

  @MainActor
  func testTabletRecordedPlayingPhraseEntryAppearance() {
    measureTabletLyricsPanel(query: "H4UNT Baldgirl", artist: "Baldgirl", provider: "LRCLIB", position: 21)
  }

  nonisolated private func lyricReadingBand(in viewport: CGRect) -> ClosedRange<CGFloat> {
    (viewport.minY + viewport.height * 0.15)...(viewport.minY + viewport.height * 0.68)
  }

  @MainActor
  func testTabletWordLyricsRetainPositionAcrossRotation() {
    verifyTabletLyricsRotation(wordTimed: true)
  }

  @MainActor
  func testTabletPhraseLyricsRetainPositionAcrossRotation() {
    verifyTabletLyricsRotation(wordTimed: false)
  }

  @MainActor
  func testTabletPlayingWordLyricsContinueAcrossRotation() {
    verifyTabletLyricsRotation(wordTimed: true, playing: true)
  }

  @MainActor
  func testTabletPlayingPhraseLyricsContinueAcrossRotation() {
    verifyTabletLyricsRotation(wordTimed: false, playing: true)
  }

  @MainActor
  func testTabletWordLyricsResumeFollowingAfterManualScroll() {
    verifyTabletLyricsFollowAfterManualScroll(wordTimed: true)
  }

  @MainActor
  func testTabletPhraseLyricsResumeFollowingAfterManualScroll() {
    verifyTabletLyricsFollowAfterManualScroll(wordTimed: false)
  }

  @MainActor
  func testTabletDenseLyricsResumeFollowingAfterManualScroll() {
    verifyTabletLyricsFollowAfterManualScroll(wordTimed: true, profilePrefix: "dense-")
  }

  @MainActor
  func testTabletWordCueMotionWithoutInteracting() {
    exerciseTabletCueMotion(wordTimed: true)
  }

  @MainActor
  func testTabletPhraseCueMotionWithoutInteracting() {
    exerciseTabletCueMotion(wordTimed: false)
  }

  @MainActor
  func testTabletRapidWordCuesWithBackingVocalsKeepFollowing() {
    exerciseTabletCueMotion(wordTimed: true, profilePrefix: "rapid-")
  }

  @MainActor
  func testTabletDenseWordCuesWithWrappedLinesKeepFollowing() {
    exerciseTabletCueMotion(wordTimed: true, profilePrefix: "dense-")
  }

  @MainActor
  func testTabletSustainedSyllablesKeepFollowingAfterTheirHaloReleases() {
    exerciseTabletCueMotion(wordTimed: true, profilePrefix: "held-")
  }

  @MainActor
  func testTabletBackingVocalHoldsTheReadingAnchorUntilItEnds() {
    XCUIDevice.shared.orientation = .landscapeLeft
    let app = XCUIApplication()
    app.launchArguments = ["--ui-test-player", "--ui-test-muted", "--ui-test-lyrics", "--ui-test-transport-local",
      "--ui-test-tablet-lyrics=duet-words", "-AppleLanguages", "(en)"]
    app.launch()
    let viewport = app.scrollViews["lyricsViewport"]
    let transport = app.buttons["playerTransportToggle"]
    let lead = viewport.buttons["lyricRow-0"]
    let next = viewport.buttons["lyricRow-1"]
    guard lead.waitForExistence(timeout: 20), transport.waitForExistence(timeout: 8) else {
      XCTFail("Missing duet lyrics")
      return
    }

    let active = NSPredicate(format: "value == 'Current lyric'")
    lead.tap()
    XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: active, object: lead)],
      timeout: 5), .completed)
    let before = lead.frame.minY
    next.tap()
    XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: active, object: next)],
      timeout: 6), .completed)
    XCTAssertTrue(active.evaluate(with: lead))
    XCTAssertEqual(lead.frame.minY, before, accuracy: 3)
    transport.tap()
    let following = NSPredicate { _, _ in next.exists && !active.evaluate(with: lead) && lead.frame.minY < before - 12 }
    XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: following, object: nil)], timeout: 4),
      .completed)
    XCTAssertEqual(transport.label, "Pause")
  }

  @MainActor
  func testTabletPausedSeekBeforeTheFirstCueReturnsToTheTop() {
    XCUIDevice.shared.orientation = .landscapeLeft
    let app = XCUIApplication()
    app.launchArguments = ["--ui-test-player", "--ui-test-muted", "--ui-test-lyrics", "--ui-test-transport-local",
      "--ui-test-isolated-settings", "--ui-test-tablet-lyrics=words", "-AppleLanguages", "(en)"]
    app.launch()
    let viewport = app.scrollViews["lyricsViewport"]
    let slider = app.sliders["Playback position"]
    guard slider.waitForExistence(timeout: 20), viewport.waitForExistence(timeout: 10) else {
      XCTFail("Missing local reader")
      return
    }
    let first = viewport.buttons["lyricRow-0"]
    let firstIsInView = NSPredicate { _, _ in first.exists && viewport.frame.intersects(first.frame) }
    XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: firstIsInView, object: nil)],
      timeout: 5), .completed, "The first line must be visible while waiting to sing")
    let initialPosition = first.frame.minY
    slider.adjust(toNormalizedSliderPosition: 0.6)
    let current = viewport.buttons.matching(NSPredicate(format: "value == 'Current lyric'")).firstMatch
    XCTAssertTrue(current.waitForExistence(timeout: 5))
    XCTAssertNotEqual(current.identifier, "lyricRow-0")
    var seekPercent = Int((slider.value as? String ?? "").filter(\.isNumber)) ?? 100
    for _ in 0..<4 where seekPercent > 1 {
      slider.adjust(toNormalizedSliderPosition: 0)
      seekPercent = Int((slider.value as? String ?? "").filter(\.isNumber)) ?? 100
    }
    XCTAssertLessThanOrEqual(seekPercent, 1)
    XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: firstIsInView, object: nil)],
      timeout: 5), .completed, "Seeking to the silent introduction must restore the first line")
    XCTAssertEqual(first.frame.minY, initialPosition, accuracy: 3)
    XCTAssertNotEqual(first.value as? String, "Current lyric")
    XCTAssertEqual(app.buttons["playerTransportToggle"].label, "Play")
  }

  @MainActor
  func testTabletWrappedOpeningPhraseStaysInPlaceWhenTheWordsBegin() {
    XCUIDevice.shared.orientation = .landscapeLeft
    let app = XCUIApplication()
    app.launchArguments = ["--ui-test-player", "--ui-test-muted", "--ui-test-lyrics", "--ui-test-transport-local",
      "--ui-test-isolated-settings", "--ui-test-tablet-lyrics=opening-words", "-AppleLanguages", "(en)"]
    app.launch()
    let first = app.scrollViews["lyricsViewport"].buttons["lyricRow-0"]
    let transport = app.buttons["playerTransportToggle"]
    guard first.waitForExistence(timeout: 20), transport.waitForExistence(timeout: 8) else {
      XCTFail("Missing opening phrase")
      return
    }
    let active = NSPredicate(format: "value == 'Current lyric'")
    XCTAssertFalse(active.evaluate(with: first))
    let waiting = first.frame
    XCTAssertGreaterThan(waiting.height, 80)
    transport.tap()
    XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: active, object: first)],
      timeout: 5), .completed)
    XCTAssertEqual(first.frame.minY, waiting.minY, accuracy: 3)
  }

  @MainActor
  func testTabletPositiveLyricsOffsetDelaysTheFirstPhraseAtZero() {
    XCUIDevice.shared.orientation = .landscapeLeft
    let app = XCUIApplication()
    app.launchArguments = ["--ui-test-player", "--ui-test-muted", "--ui-test-lyrics", "--ui-test-transport-local",
      "--ui-test-isolated-settings", "--ui-test-tablet-lyrics=zero-phrases", "-AppleLanguages", "(en)"]
    app.launch()
    let first = app.scrollViews["lyricsViewport"].buttons["lyricRow-0"]
    let transport = app.buttons["playerTransportToggle"]
    guard first.waitForExistence(timeout: 20), transport.waitForExistence(timeout: 8) else {
      XCTFail("Missing line at the start of playback")
      return
    }

    let active = NSPredicate(format: "value == 'Current lyric'")
    XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: active, object: first)],
      timeout: 5), .completed)
    app.buttons["playerMore"].tap()
    let offsetAction = app.buttons["Lyrics offset"].firstMatch
    guard offsetAction.waitForExistence(timeout: 5) else { XCTFail("Missing lyrics offset action"); return }
    offsetAction.tap()
    let offset = app.sliders["lyricsOffsetSlider"]
    guard offset.waitForExistence(timeout: 5) else { XCTFail("Missing lyrics offset slider"); return }
    offset.adjust(toNormalizedSliderPosition: 0.75)
    let displayedOffset = app.staticTexts["lyricsOffsetValue"].label
    XCTAssertTrue(displayedOffset.hasPrefix("+"))
    print("TABLET_LYRIC_OFFSET \(displayedOffset)")
    app.buttons["lyricsOffsetClose"].tap()
    XCTAssertTrue(first.waitForExistence(timeout: 5))
    XCTAssertFalse(active.evaluate(with: first))
    XCTAssertEqual(transport.label, "Play")

    first.tap()
    XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: active, object: first)],
      timeout: 5), .completed)
    XCTAssertEqual(transport.label, "Play")
  }

  @MainActor
  func testTabletLyricButtonSeeksWithoutStartingPausedPlayback() {
    XCUIDevice.shared.orientation = .landscapeLeft
    let app = XCUIApplication()
    app.launchArguments = ["--ui-test-player", "--ui-test-muted", "--ui-test-lyrics", "--ui-test-transport-local",
      "--ui-test-tablet-lyrics=phrases", "-AppleLanguages", "(en)"]
    app.launch()
    let viewport = app.scrollViews["lyricsViewport"]
    let line = viewport.buttons["lyricRow-1"]
    let transport = app.buttons["playerTransportToggle"]
    guard line.waitForExistence(timeout: 20), transport.waitForExistence(timeout: 10) else {
      XCTFail("Missing selectable lyric")
      return
    }
    XCTAssertTrue(line.isHittable)
    line.tap()
    let chosen = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == 'Current lyric'"), object: line)
    XCTAssertEqual(XCTWaiter.wait(for: [chosen], timeout: 5), .completed)
    XCTAssertEqual(transport.label, "Play")
  }

  @MainActor
  func testTabletTappingALyricWithHiddenControlsSeeksOnce() {
    XCUIDevice.shared.orientation = .portrait
    defer { XCUIDevice.shared.orientation = .landscapeLeft }
    let app = XCUIApplication()
    app.launchArguments = ["--ui-test-player", "--ui-test-muted", "--ui-test-lyrics", "--ui-test-transport-local",
      "--ui-test-tablet-lyrics=phrases", "-AppleLanguages", "(en)"]
    app.launch()
    let viewport = app.scrollViews["lyricsViewport"]
    let transport = app.buttons["playerTransportToggle"]
    let firstTarget = viewport.buttons["lyricRow-1"]
    let nextTarget = viewport.buttons["lyricRow-2"]
    guard firstTarget.waitForExistence(timeout: 20), transport.waitForExistence(timeout: 10) else {
      XCTFail("Missing local reader")
      return
    }

    XCTAssertEqual(transport.label, "Play")
    firstTarget.tap()
    let active = NSPredicate(format: "value == 'Current lyric'")
    let hidden = NSPredicate { _, _ in !transport.exists || !transport.isHittable }
    XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: active, object: firstTarget)],
      timeout: 5), .completed)
    XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: hidden, object: nil)], timeout: 5),
      .completed)
    XCTAssertTrue(nextTarget.isHittable)
    nextTarget.tap()
    XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: active, object: nextTarget)],
      timeout: 5), .completed)
    XCTAssertTrue(hidden.evaluate(with: nil))
  }

  @MainActor
  func testTabletTappingALyricWithHiddenControlsKeepsPlaying() {
    XCUIDevice.shared.orientation = .portrait
    defer { XCUIDevice.shared.orientation = .landscapeLeft }
    let app = XCUIApplication()
    app.launchArguments = ["--ui-test-player", "--ui-test-muted", "--ui-test-lyrics", "--ui-test-transport-local",
      "--ui-test-tablet-lyrics=held-words", "-AppleLanguages", "(en)"]
    app.launch()
    let viewport = app.scrollViews["lyricsViewport"]
    let transport = app.buttons["playerTransportToggle"]
    guard viewport.waitForExistence(timeout: 20), transport.waitForExistence(timeout: 8) else {
      XCTFail("Missing portrait reader")
      return
    }

    transport.tap()
    let hidden = NSPredicate { _, _ in !transport.exists || !transport.isHittable }
    XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: hidden, object: nil)], timeout: 12),
      .completed)
    let active = NSPredicate(format: "value == 'Current lyric'")
    let target = viewport.buttons["lyricRow-5"]
    XCTAssertTrue(target.isHittable)
    XCTAssertFalse(active.evaluate(with: target))
    target.tap()
    XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: active, object: target)],
      timeout: 3), .completed)
    XCTAssertTrue(hidden.evaluate(with: nil))
    viewport.coordinate(withNormalizedOffset: CGVector(dx: 0.99, dy: 0.82)).tap()
    let playing = NSPredicate { _, _ in transport.exists && transport.isHittable && transport.label == "Pause" }
    XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: playing, object: nil)], timeout: 5),
      .completed)
  }

  @MainActor
  func testTabletInstrumentalCueHandsOffToTheFirstWords() {
    XCUIDevice.shared.orientation = .landscapeLeft
    let app = XCUIApplication()
    app.launchArguments = ["--ui-test-player", "--ui-test-muted", "--ui-test-lyrics", "--ui-test-transport-local",
      "--ui-test-tablet-lyrics=intro-words", "--ui-test-isolated-settings",
      "--ui-test-audit-tablet-scroll", "-AppleLanguages", "(en)"]
    app.launch()
    let viewport = app.scrollViews["lyricsViewport"]
    let intro = viewport.descendants(matching: .any).matching(identifier: "lyricRow-0").firstMatch
    guard intro.waitForExistence(timeout: 20) else { XCTFail("Missing instrumental cue"); return }
    XCTAssertEqual(intro.label, "Instrumental")
    XCTAssertEqual(intro.value as? String, "Current lyric")
    let viewportFrame = viewport.frame
    let initialReadingPosition = (intro.frame.midY - viewportFrame.minY) / viewportFrame.height
    XCTAssertGreaterThan(initialReadingPosition, 0.28)
    XCTAssertLessThan(initialReadingPosition, 0.49)
    let transport = app.buttons["playerTransportToggle"]
    XCTAssertEqual(transport.label, "Play")
    transport.tap()
    let first = viewport.buttons["lyricRow-1"]
    let sung = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == 'Current lyric'"), object: first)
    guard XCTWaiter.wait(for: [sung], timeout: 16) == .completed else {
      XCTFail("The first phrase did not take over from the instrumental cue")
      return
    }
    XCTAssertTrue(viewport.frame.intersects(first.frame))
    XCTAssertEqual(transport.label, "Pause")
  }

  @MainActor
  func testTabletPausedLyricsKeepTheirAnchorThroughPanelRoundTrips() {
    XCUIDevice.shared.orientation = .landscapeLeft
    defer { XCUIDevice.shared.orientation = .landscapeLeft }
    let app = XCUIApplication()
    app.launchArguments = ["--ui-test-player", "--ui-test-muted", "--ui-test-lyrics", "--ui-test-transport-local",
      "--ui-test-tablet-lyrics=words", "-AppleLanguages", "(en)"]
    app.launch()
    let slider = app.sliders["Playback position"]
    let lyrics = app.buttons["playerLyrics"]
    let viewport = app.scrollViews["lyricsViewport"]
    let current = viewport.buttons.matching(NSPredicate(format: "value == 'Current lyric'")).firstMatch
    guard slider.waitForExistence(timeout: 20), lyrics.waitForExistence(timeout: 10) else {
      XCTFail("Missing player controls")
      return
    }

    slider.adjust(toNormalizedSliderPosition: 0.53)
    guard current.waitForExistence(timeout: 5) else { XCTFail("Missing paused cue"); return }
    let cue = current.identifier
    let readingPosition = current.frame.midY
    let closed = NSPredicate(format: "selected == false")
    let opened = NSPredicate(format: "selected == true")
    for orientation in [UIDeviceOrientation.landscapeLeft, .portrait, .landscapeLeft] {
      XCUIDevice.shared.orientation = orientation
      let lyrics = app.buttons.matching(identifier: "playerLyrics").firstMatch
      let playerLayoutReady = NSPredicate { _, _ in
        let frame = app.frame
        return (frame.width > frame.height) == orientation.isLandscape && lyrics.isHittable && lyrics.isSelected
      }
      guard XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: playerLayoutReady, object: nil)],
        timeout: 8) == .completed else { XCTFail("The lyrics control did not settle after rotation"); return }
      for _ in 0..<3 {
        lyrics.tap()
        let closedPanel = XCTNSPredicateExpectation(predicate: closed, object: lyrics)
        XCTAssertEqual(XCTWaiter.wait(for: [closedPanel], timeout: 3), .completed)
        lyrics.tap()
        let openedPanel = XCTNSPredicateExpectation(predicate: opened, object: lyrics)
        XCTAssertEqual(XCTWaiter.wait(for: [openedPanel], timeout: 3), .completed)
        guard current.waitForExistence(timeout: 5) else { XCTFail("Cue disappeared after panel swap"); return }
        XCTAssertEqual(current.identifier, cue)
        XCTAssertTrue(viewport.frame.intersects(current.frame))
      }
    }
    XCTAssertEqual(current.frame.midY, readingPosition, accuracy: 3)
    XCTAssertEqual(app.buttons["playerTransportToggle"].label, "Play")
  }

  @MainActor
  func testTabletPortraitLyricsViewportStaysStableWhenControlsFade() {
    XCUIDevice.shared.orientation = .portrait
    defer { XCUIDevice.shared.orientation = .landscapeLeft }
    let app = XCUIApplication()
    app.launchArguments = ["--ui-test-player", "--ui-test-muted", "--ui-test-lyrics", "--ui-test-transport-local",
      "--ui-test-tablet-lyrics=phrases", "-AppleLanguages", "(en)"]
    app.launch()
    let viewport = app.scrollViews["lyricsViewport"]
    let transport = app.buttons["playerTransportToggle"]
    guard viewport.waitForExistence(timeout: 20), transport.waitForExistence(timeout: 8) else {
      XCTFail("Missing portrait reader")
      return
    }

    let readingFrame = viewport.frame
    transport.tap()
    let hidden = NSPredicate { _, _ in !transport.exists || !transport.isHittable }
    XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: hidden, object: nil)], timeout: 12),
      .completed)
    XCTAssertEqual(viewport.frame.height, readingFrame.height, accuracy: 1)
    XCTAssertEqual(viewport.frame.minY, readingFrame.minY, accuracy: 1)

    viewport.coordinate(withNormalizedOffset: CGVector(dx: 0.99, dy: 0.8)).tap()
    let visible = NSPredicate { _, _ in transport.exists && transport.isHittable }
    XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: visible, object: nil)], timeout: 5),
      .completed)
    XCTAssertEqual(transport.label, "Pause")
    XCTAssertEqual(viewport.frame.height, readingFrame.height, accuracy: 1)
  }

  @MainActor
  func testTabletSwitchingTracksWhileReadingReplacesTheLyricsDocument() {
    XCUIDevice.shared.orientation = .landscapeLeft
    let app = XCUIApplication()
    app.launchArguments = ["--ui-test-player", "--ui-test-muted", "--ui-test-lyrics", "--ui-test-transport-local",
      "--ui-test-tablet-lyrics=words", "-AppleLanguages", "(en)"]
    app.launch()
    let viewport = app.scrollViews["lyricsViewport"]
    let firstRow = viewport.buttons["lyricRow-0"]
    let next = app.buttons["playerNext"]
    guard firstRow.waitForExistence(timeout: 20), next.waitForExistence(timeout: 10) else {
      XCTFail("Missing two-track fixture")
      return
    }

    func openingPhrase(_ prefix: String) -> XCUIElement {
      viewport.buttons.matching(NSPredicate(format: "identifier == %@ AND label BEGINSWITH %@",
        "lyricRow-0", prefix)).firstMatch
    }
    XCTAssertTrue(openingPhrase("Through the window").exists)
    for _ in 0..<3 {
      next.tap()
      guard openingPhrase("The second melody").waitForExistence(timeout: 5) else {
        XCTFail("The opening phrase of the second track did not appear")
        return
      }
      next.tap()
      guard openingPhrase("Through the window").waitForExistence(timeout: 5) else {
        XCTFail("The opening phrase of the first track did not appear")
        return
      }
    }
  }

  @MainActor
  func testTabletPlaybackKeepsFollowingThroughRepeatedPanelSwitches() {
    XCUIDevice.shared.orientation = .landscapeLeft
    let app = XCUIApplication()
    app.launchArguments = ["--ui-test-player", "--ui-test-muted", "--ui-test-lyrics", "--ui-test-transport-local",
      "--ui-test-tablet-lyrics=words", "--ui-test-audit-tablet-scroll", "-AppleLanguages", "(en)"]
    app.launch()
    let transport = app.buttons["playerTransportToggle"]
    let queue = app.buttons["playerQueue"]
    let lyrics = app.buttons["playerLyrics"]
    let viewport = app.scrollViews["lyricsViewport"]
    let current = NSPredicate(format: "value == 'Current cue visible'")
    guard transport.waitForExistence(timeout: 20), viewport.waitForExistence(timeout: 10) else {
      XCTFail("Missing playback reader")
      return
    }

    transport.tap()
    for _ in 0..<3 {
      queue.tap()
      lyrics.tap()
      lyrics.tap()
      lyrics.tap()
      XCTAssertEqual(transport.label, "Pause")
      XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: current, object: viewport)],
        timeout: 5), .completed)
    }
    transport.tap()
    XCTAssertEqual(transport.label, "Play")
  }

  @MainActor
  func testTabletLyricsCatchUpAfterCancellingAndCompletingADragToClose() {
    XCUIDevice.shared.orientation = .landscapeLeft
    let app = XCUIApplication()
    app.launchArguments = ["--ui-test-player", "--ui-test-muted", "--ui-test-lyrics", "--ui-test-transport-local",
      "--ui-test-tablet-lyrics=phrases", "--ui-test-audit-tablet-scroll", "-AppleLanguages", "(en)"]
    app.launch()
    let viewport = app.scrollViews["lyricsViewport"]
    let transport = app.buttons["playerTransportToggle"]
    let close = app.buttons["Close player"]
    guard viewport.waitForExistence(timeout: 20), close.waitForExistence(timeout: 8) else {
      XCTFail("Missing lyrics panel")
      return
    }

    transport.tap()
    let inView = NSPredicate(format: "value == 'Current cue visible'")
    XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: inView, object: viewport)],
      timeout: 8), .completed)
    let start = close.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.85))
    let short = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.17))
    start.press(forDuration: 0.1, thenDragTo: short, withVelocity: XCUIGestureVelocity(rawValue: 75),
      thenHoldForDuration: 0.4)
    XCTAssertTrue(close.isHittable)
    XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: inView, object: viewport)],
      timeout: 5), .completed)
    XCTAssertEqual(transport.label, "Pause")

    let bottom = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.92))
    start.press(forDuration: 0.1, thenDragTo: bottom, withVelocity: .fast, thenHoldForDuration: 0.1)
    XCTAssertTrue(close.waitForNonExistence(timeout: 8))
    let mini = app.descendants(matching: .any).matching(identifier: "miniPlayer").firstMatch
    guard mini.waitForExistence(timeout: 5) else { XCTFail("Missing mini player"); return }
    mini.coordinate(withNormalizedOffset: CGVector(dx: 0.35, dy: 0.5)).tap()
    XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: inView, object: viewport)],
      timeout: 5), .completed)
    XCTAssertEqual(transport.label, "Pause")
  }

  @MainActor
  func testTabletLyricsCatchUpAfterBackgroundAndHoldOnPause() {
    XCUIDevice.shared.orientation = .landscapeLeft
    let app = XCUIApplication()
    app.launchArguments = ["--ui-test-player", "--ui-test-muted", "--ui-test-lyrics", "--ui-test-transport-local",
      "--ui-test-tablet-lyrics=words", "-AppleLanguages", "(en)"]
    app.launch()
    let transport = app.buttons["playerTransportToggle"]
    let viewport = app.scrollViews["lyricsViewport"]
    let current = viewport.buttons.matching(NSPredicate(format: "value == 'Current lyric'")).firstMatch
    guard transport.waitForExistence(timeout: 20), viewport.waitForExistence(timeout: 10) else {
      XCTFail("Missing playback reader")
      return
    }

    transport.tap()
    guard current.waitForExistence(timeout: 6) else { XCTFail("Missing playing lyric"); return }
    let beforeBackgrounding = current.identifier
    XCUIDevice.shared.press(.home)
    RunLoop.current.run(until: Date().addingTimeInterval(4))
    app.activate()
    guard current.waitForExistence(timeout: 6) else { XCTFail("Missing lyric after returning"); return }
    XCTAssertNotEqual(current.identifier, beforeBackgrounding)
    XCTAssertEqual(transport.label, "Pause")
    XCTAssertTrue(viewport.frame.intersects(current.frame))

    transport.tap()
    let paused = current.identifier
    XCUIDevice.shared.press(.home)
    RunLoop.current.run(until: Date().addingTimeInterval(2))
    app.activate()
    guard current.waitForExistence(timeout: 6) else { XCTFail("Missing paused lyric"); return }
    XCTAssertEqual(transport.label, "Play")
    XCTAssertEqual(current.identifier, paused)
    XCTAssertTrue(viewport.frame.intersects(current.frame))
  }

  @MainActor
  func testTabletLocalLyricsPanelCadenceDuringPlayback() {
    measureLocalTabletLyricsPanel(playing: true)
  }

  @MainActor
  func testTabletLocalLyricsPanelCadenceBeforePlayback() {
    measureLocalTabletLyricsPanel(playing: false)
  }

  @MainActor
  private func measureLocalTabletLyricsPanel(playing: Bool) {
    XCUIDevice.shared.orientation = .landscapeLeft
    let app = XCUIApplication()
    app.launchArguments = ["--ui-test-player", "--ui-test-muted", "--ui-test-lyrics", "--ui-test-transport-local",
      "--ui-test-tablet-lyrics=words", "-AppleLanguages", "(en)"]
    app.launch()
    let viewport = app.scrollViews["lyricsViewport"]
    let transport = app.buttons["playerTransportToggle"]
    let lyrics = app.buttons["playerLyrics"]
    guard viewport.waitForExistence(timeout: 20), transport.waitForExistence(timeout: 10),
      lyrics.waitForExistence(timeout: 5) else { XCTFail("Missing measurement controls"); return }

    XCTAssertEqual(transport.label, "Play")
    if playing { transport.tap() }
    let expectedState = playing ? "Pause" : "Play"
    XCTAssertEqual(transport.label, expectedState)
    let options = XCTMeasureOptions()
    options.iterationCount = 3
    measure(metrics: [XCTHitchMetric(application: app)], options: options) {
      lyrics.tap()
      RunLoop.current.run(until: Date().addingTimeInterval(0.65))
      lyrics.tap()
      RunLoop.current.run(until: Date().addingTimeInterval(0.55))
    }

    XCTAssertTrue(lyrics.isSelected)
    if !playing { XCTAssertEqual(transport.label, expectedState) }
  }

  @MainActor
  private func exerciseTabletCueMotion(wordTimed: Bool, profilePrefix: String = "") {
    XCUIDevice.shared.orientation = .landscapeLeft
    let app = XCUIApplication()
    app.launchArguments = ["--ui-test-player", "--ui-test-muted", "--ui-test-lyrics", "--ui-test-transport-local",
      "--ui-test-tablet-lyrics=" + profilePrefix + (wordTimed ? "words" : "phrases"),
      "--ui-test-audit-tablet-scroll",
      "-AppleLanguages", "(en)"]
    app.launch()
    let transport = app.buttons["playerTransportToggle"]
    let viewport = app.scrollViews["lyricsViewport"]
    guard transport.waitForExistence(timeout: 20), viewport.waitForExistence(timeout: 20) else {
      XCTFail("Missing local reader")
      return
    }

    transport.tap()
    let active = viewport.descendants(matching: .any).matching(NSPredicate(
      format: "identifier BEGINSWITH 'lyricRow-' AND value == 'Current lyric'")).firstMatch
    guard active.waitForExistence(timeout: 10) else { XCTFail("Missing first cue"); return }
    let initial = active.identifier
    RunLoop.current.run(until: Date().addingTimeInterval(10))
    XCTAssertNotEqual(active.identifier, initial)
    XCTAssertTrue(viewport.frame.intersects(active.frame))
    XCTAssertEqual(transport.label, "Pause")
    transport.tap()
  }

  @MainActor
  private func verifyTabletLyricsFollowAfterManualScroll(wordTimed: Bool, profilePrefix: String = "") {
    XCUIDevice.shared.orientation = .landscapeLeft
    let app = XCUIApplication()
    app.launchArguments = ["--ui-test-player", "--ui-test-muted", "--ui-test-lyrics", "--ui-test-transport-local",
      "--ui-test-tablet-lyrics=" + profilePrefix + (wordTimed ? "words" : "phrases"), "--ui-test-audit-tablet-scroll",
      "-AppleLanguages", "(en)"]
    app.launch()

    let viewport = app.scrollViews["lyricsViewport"]
    let slider = app.sliders["Playback position"]
    let transport = app.buttons["playerTransportToggle"]
    guard slider.waitForExistence(timeout: 20), viewport.waitForExistence(timeout: 20) else {
      XCTFail("Missing local reader before starting playback")
      return
    }
    slider.adjust(toNormalizedSliderPosition: 0.46)
    XCTAssertEqual(transport.label, "Play")
    transport.tap()
    let activeIsVisible = NSPredicate(format: "value == 'Current cue visible'")
    guard XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: activeIsVisible, object: viewport)], timeout: 15) == .completed
    else { XCTFail("No active lyric in the viewport before scrolling"); return }

    let start = viewport.coordinate(withNormalizedOffset: CGVector(dx: 0.53, dy: 0.16))
    let end = viewport.coordinate(withNormalizedOffset: CGVector(dx: 0.53, dy: 0.84))
    start.press(forDuration: 0.1, thenDragTo: end, withVelocity: .fast, thenHoldForDuration: 0)
    XCTAssertFalse(activeIsVisible.evaluate(with: viewport), "Manual scrolling should move away from the active lyric")
    RunLoop.current.run(until: Date().addingTimeInterval(0.7))
    XCTAssertFalse(activeIsVisible.evaluate(with: viewport), "The player must leave time to browse distant lyrics")
    XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: activeIsVisible, object: viewport)],
      timeout: 12), .completed, "Playback should return to the current lyric after manual scrolling")
  }

  @MainActor
  private func verifyTabletLyricsRotation(wordTimed: Bool, playing: Bool = false) {
    XCUIDevice.shared.orientation = .landscapeLeft
    defer { XCUIDevice.shared.orientation = .landscapeLeft }
    let app = XCUIApplication()
    app.launchArguments = ["--ui-test-player", "--ui-test-muted", "--ui-test-lyrics", "--ui-test-transport-local",
      "--ui-test-tablet-lyrics=" + (wordTimed ? "words" : "phrases"), "-AppleLanguages", "(en)"]
    app.launch()
    let slider = app.sliders["Playback position"]
    let initialTransport = app.buttons["playerTransportToggle"]
    guard slider.waitForExistence(timeout: 20) else { XCTFail("Missing playback slider"); return }
    slider.adjust(toNormalizedSliderPosition: 0.23)
    if playing { initialTransport.tap() }
    let active = app.descendants(matching: .any).matching(NSPredicate(
      format: "identifier BEGINSWITH 'lyricRow-' AND value == 'Current lyric'")).firstMatch
    guard active.waitForExistence(timeout: 45) else { XCTFail("Missing current phrase"); return }
    RunLoop.current.run(until: Date().addingTimeInterval(0.7))
    let identity = active.identifier
    let initialY = active.frame.midY
    let initialLabel = active.label
    let initialViewport = app.scrollViews["lyricsViewport"]
    if !playing {
      XCTAssertTrue(lyricReadingBand(in: initialViewport.frame).contains(initialY),
        "A paused seek must anchor the active phrase before rotation (row y=\(initialY), viewport=\(initialViewport.frame))")
    }
    for orientation in [UIDeviceOrientation.portrait, .landscapeLeft] {
      XCUIDevice.shared.orientation = orientation
      RunLoop.current.run(until: Date().addingTimeInterval(1))
      if !playing {
        XCTAssertEqual(active.identifier, identity)
        XCTAssertEqual(active.label, initialLabel)
      }
      let viewport = app.scrollViews["lyricsViewport"]
      let transport = app.buttons.matching(NSPredicate(
        format: "identifier IN %@", ["playerTransportToggle", "miniTransportToggle"])).firstMatch
      if !transport.waitForExistence(timeout: 1) || !transport.isHittable {
        viewport.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.8)).tap()
        RunLoop.current.run(until: Date().addingTimeInterval(0.9))
      }
      guard transport.waitForExistence(timeout: 3) else { XCTFail("Missing transport after rotation"); return }
      XCTAssertEqual(transport.label, playing ? "Pause" : "Play")
      XCTAssertTrue(active.frame.intersects(viewport.frame), "Rotation must keep the active phrase visible")
      if !playing {
        XCTAssertTrue(lyricReadingBand(in: viewport.frame).contains(active.frame.midY),
          "Rotation must place the same paused phrase in the reading area")
      }
      if !playing && orientation == .landscapeLeft {
        XCTAssertEqual(active.frame.midY, initialY, accuracy: 3)
      }
      print("TABLET_ROTATION wordTimed=\(wordTimed) playing=\(playing) orientation=\(orientation.rawValue) y=\(active.frame.midY) viewport=\(viewport.frame)")
      RunLoop.current.run(until: Date().addingTimeInterval(3))
    }
    if playing {
      let advanced = XCTNSPredicateExpectation(
        predicate: NSPredicate(format: "identifier != %@", identity), object: active)
      XCTAssertEqual(XCTWaiter.wait(for: [advanced], timeout: 15), .completed,
        "The current phrase must continue advancing after rotation")
      app.buttons["playerTransportToggle"].tap()
    }
  }

  @MainActor
  func testTabletSeekingInArtworkAnchorsLyricsBeforeEntry() {
    XCUIDevice.shared.orientation = .landscapeLeft
    let app = XCUIApplication()
    app.launchArguments = ["--ui-test-player", "--ui-test-muted", "--ui-test-adele-reference",
      "--ui-test-position=30", "--ui-test-paused", "-AppleLanguages", "(en)"]
    app.launch()
    let lyrics = app.buttons["playerLyrics"]
    XCTAssertTrue(lyrics.waitForExistence(timeout: 45))
    lyrics.tap()
    let active = app.descendants(matching: .any).matching(NSPredicate(
      format: "identifier BEGINSWITH 'lyricRow-' AND value == 'Current lyric'")).firstMatch
    XCTAssertTrue(active.waitForExistence(timeout: 20))
    let first = active.identifier
    lyrics.tap()
    let slider = app.sliders["Playback position"]
    XCTAssertTrue(slider.waitForExistence(timeout: 5))
    slider.coordinate(withNormalizedOffset: CGVector(dx: 0.13, dy: 0.5))
      .press(forDuration: 0.1, thenDragTo: slider.coordinate(withNormalizedOffset: CGVector(dx: 0.03, dy: 0.5)),
        withVelocity: .slow, thenHoldForDuration: 0)
    lyrics.tap()
    let changed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "identifier != %@", first), object: active)
    guard XCTWaiter.wait(for: [changed], timeout: 5) == .completed else {
      XCTFail("Seeking did not select a different phrase; slider value: \(slider.value ?? "")")
      return
    }
    let viewport = app.scrollViews["lyricsViewport"]
    let visible = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
      active.exists && viewport.exists && active.frame.intersects(viewport.frame)
    }, object: nil)
    XCTAssertEqual(XCTWaiter.wait(for: [visible], timeout: 5), .completed)
    let initialY = active.frame.minY
    RunLoop.current.run(until: Date().addingTimeInterval(0.7))
    XCTAssertEqual(active.frame.minY, initialY, accuracy: 2,
      "Opening lyrics after seeking must anchor the new phrase before its entry, without a second scroll")
    print("TABLET_LYRIC_ENTRY_AFTER_SEEK stable=true")
  }

  @MainActor
  func testTabletWordLyricsPanelHitches() {
    measureTabletLyricsPanel(query: "Blinding Lights The Weeknd", artist: "The Weeknd", provider: "BINI_LYRICS")
  }

  @MainActor
  func testTabletPhraseLyricsPanelHitches() {
    measureTabletLyricsPanel(query: "H4UNT Baldgirl", artist: "Baldgirl", provider: "LRCLIB")
  }

  @MainActor
  func testTabletPrettyDistractionBiniReference() {
    measureTabletLyricsPanel(query: "Pretty Distraction SkyDxddy", artist: "SkyDxddy",
      provider: "BINI_LYRICS", paused: true, position: 14)
  }

  @MainActor
  func testTabletCapturePhraseAppearanceAtNativeReference() {
    measureTabletLyricsPanel(query: "Pretty Distraction SkyDxddy", artist: "SkyDxddy",
      provider: "BINI_LYRICS", paused: true, position: 14, captureEntry: "phrase-paused-reference")
  }

  @MainActor
  func testTabletCaptureLatePhraseAppearanceAtNativeReference() {
    measureTabletLyricsPanel(query: "Pretty Distraction SkyDxddy", artist: "SkyDxddy",
      provider: "BINI_LYRICS", paused: true, position: 90, captureEntry: "late-phrase-reference")
  }

  @MainActor
  func testTabletCaptureEarlyWordAppearanceAtNativeReference() {
    measureTabletLyricsPanel(query: "Blinding Lights The Weeknd", artist: "The Weeknd",
      provider: "BINI_LYRICS", paused: true, position: 32, captureEntry: "early-word-reference")
  }

  @MainActor
  func testCaptureTabletPlainPortraitGlyphGeometry() {
    defer { XCUIDevice.shared.orientation = .landscapeLeft }
    measureTabletLyricsPanel(query: "Pretty Distraction SkyDxddy", artist: "SkyDxddy",
      provider: "BINI_LYRICS", paused: true, position: 14)
    XCUIDevice.shared.orientation = .portrait
    RunLoop.current.run(until: Date().addingTimeInterval(1.5))
    let app = XCUIApplication()
    let current = app.descendants(matching: .any).matching(NSPredicate(
      format: "identifier BEGINSWITH 'lyricRow-' AND value == 'Current lyric'")).firstMatch
    XCTAssertTrue(current.exists)
    XCTAssertTrue(current.frame.intersects(app.scrollViews["lyricsViewport"].frame))
    print("APP_PLAIN_PORTRAIT_GLYPH_GEOMETRY frame=\(current.frame) label=\(current.label)")
    let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
    shot.name = "BitchPlay plain lyrics portrait glyph reference"
    shot.lifetime = .keepAlways
    add(shot)
  }

  @MainActor
  func testCaptureTabletFirstPlainPortraitGlyphGeometry() {
    defer { XCUIDevice.shared.orientation = .landscapeLeft }
    measureTabletLyricsPanel(query: "Pretty Distraction SkyDxddy", artist: "SkyDxddy",
      provider: "BINI_LYRICS", paused: true, position: 8)
    XCUIDevice.shared.orientation = .portrait
    RunLoop.current.run(until: Date().addingTimeInterval(1.5))
    let app = XCUIApplication()
    let current = app.descendants(matching: .any).matching(NSPredicate(
      format: "identifier BEGINSWITH 'lyricRow-' AND value == 'Current lyric'")).firstMatch
    XCTAssertTrue(current.exists)
    XCTAssertTrue(current.frame.intersects(app.scrollViews["lyricsViewport"].frame))
    print("APP_FIRST_PLAIN_PORTRAIT_GLYPH_GEOMETRY frame=\(current.frame) label=\(current.label)")
    let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
    shot.name = "BitchPlay first plain lyrics portrait glyph reference"
    shot.lifetime = .keepAlways
    add(shot)
  }

  @MainActor
  func testTabletPausedLyricsKeepControlsVisible() {
    measureTabletLyricsPanel(query: "Pretty Distraction SkyDxddy", artist: "SkyDxddy",
      provider: "BINI_LYRICS", paused: true, position: 14)
    let app = XCUIApplication()
    let transport = app.buttons["playerTransportToggle"]
    let viewport = app.scrollViews["lyricsViewport"]
    XCTAssertTrue(transport.isHittable)
    let before = viewport.frame
    RunLoop.current.run(until: Date().addingTimeInterval(8))
    XCTAssertTrue(transport.isHittable, "Native paused playback keeps its transport controls visible")
    XCTAssertEqual(transport.label, "Play")
    XCTAssertEqual(viewport.frame.height, before.height, accuracy: 2)
  }

  @MainActor
  func testCaptureContinuousWordHandoffsWithoutPolling() {
    XCUIDevice.shared.orientation = .landscapeLeft
    let app = XCUIApplication()
    app.launchArguments = ["--ui-test-player", "--ui-test-muted", "--ui-test-lyrics",
      "--ui-test-reference-replay", "--ui-test-track-query=Blinding Lights The Weeknd",
      "--ui-test-track-artist=The Weeknd", "--ui-test-position=32",
      "--ui-test-lyrics-provider=BINI_LYRICS", "-AppleLanguages", "(en)"]
    app.launch()
    let transport = app.buttons["playerTransportToggle"]
    guard transport.waitForExistence(timeout: 45) else { XCTFail("Missing reference player"); return }
    let playing = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == 'Pause'"), object: transport)
    guard XCTWaiter.wait(for: [playing], timeout: 20) == .completed else { XCTFail("Reference did not play"); return }
    print("APP_CONTINUOUS_HANDOFFS_START")
    RunLoop.current.run(until: Date().addingTimeInterval(12))
    XCTAssertEqual(transport.label, "Pause")
    transport.tap()
    XCTAssertEqual(transport.label, "Play")
    print("APP_CONTINUOUS_HANDOFFS_END")
  }

  @MainActor
  func testTabletUpcomingPhraseContrastAtNativeReference() {
    measureTabletLyricsPanel(query: "Pretty Distraction SkyDxddy", artist: "SkyDxddy",
      provider: "BINI_LYRICS", paused: true, position: 8)
  }

  @MainActor
  func testTabletLandscapeLyricsFitReadingColumn() {
    measureTabletLyricsPanel(query: "Pretty Distraction SkyDxddy", artist: "SkyDxddy",
      provider: "BINI_LYRICS", paused: true, position: 8)
    let app = XCUIApplication()
    let current = app.descendants(matching: .any).matching(NSPredicate(
      format: "identifier BEGINSWITH 'lyricRow-' AND value == 'Current lyric'")).firstMatch
    let viewport = app.scrollViews["lyricsViewport"]
    XCTAssertTrue(current.exists)
    XCTAssertTrue(viewport.exists)
    XCTAssertGreaterThan(current.frame.width, viewport.frame.width * 0.75)
    XCTAssertLessThan(current.frame.width, viewport.frame.width)
    XCTAssertEqual(current.frame.midX, viewport.frame.midX, accuracy: 2)

  }

  @MainActor
  func testTabletPrettyDistractionPhraseReference() {
    measureTabletLyricsPanel(query: "Pretty Distraction SkyDxddy", artist: "SkyDxddy",
      provider: "LRCLIB", paused: true, position: 8)
  }

  @MainActor
  func testTabletPausedWordLyricsPanelHitches() {
    measureTabletLyricsPanel(query: "Blinding Lights The Weeknd", artist: "The Weeknd", provider: "BINI_LYRICS", paused: true)
  }

  @MainActor
  func testTabletPausedPhraseLyricsPanelHitches() {
    measureTabletLyricsPanel(query: "H4UNT Baldgirl", artist: "Baldgirl", provider: "LRCLIB", paused: true)
  }

  @MainActor
  func testTabletUnstartedWordLyricsPanelHitches() {
    measureTabletLyricsPanel(query: "Blinding Lights The Weeknd", artist: "The Weeknd", provider: "BINI_LYRICS", paused: true, unstarted: true)
  }

  @MainActor
  func testTabletUnstartedPhraseLyricsPanelHitches() {
    measureTabletLyricsPanel(query: "H4UNT Baldgirl", artist: "Baldgirl", provider: "LRCLIB", paused: true, unstarted: true)
  }

  @MainActor
  private func measureTabletLyricsPanel(query: String, artist: String, provider: String,
    paused: Bool = false, unstarted: Bool = false, position: Double = 60, captureEntry: String? = nil) {
    XCUIDevice.shared.orientation = .landscapeLeft
    let app = XCUIApplication()
    app.launchArguments = ["--ui-test-player", "--ui-test-muted", "--ui-test-reference-replay",
      "--ui-test-track-query=" + query, "--ui-test-track-artist=" + artist,
      "--ui-test-position=" + (unstarted ? "0" : String(position)), "-AppleLanguages", "(en)"]
    if paused {
      app.launchArguments.removeAll { $0 == "--ui-test-reference-replay" }
      app.launchArguments.append("--ui-test-paused")
    }
    app.launch()
    let more = app.buttons["playerMore"]
    guard more.waitForExistence(timeout: 45) else { XCTFail("Reader did not open"); return }
    more.tap()
    let sources = app.buttons["chooseLyricsProvider"]
    guard sources.waitForExistence(timeout: 5) else { XCTFail("Missing provider picker"); return }
    sources.tap()
    let option = app.buttons["lyricsProvider-" + provider]
    guard app.buttons["lyricsProviderClose"].waitForExistence(timeout: 10) else { XCTFail("Missing provider sheet"); return }
    for _ in 0..<6 where !option.exists {
      app.otherElements["lyricsProviderSheet"].collectionViews.firstMatch.swipeUp()
    }
    guard option.waitForExistence(timeout: 5) else { XCTFail("Missing reference provider"); return }
    if option.isEnabled {
      option.tap()
      guard option.waitForNonExistence(timeout: 30) else { XCTFail("Reference lyrics did not load"); return }
    } else {
      guard option.value as? String == "Current provider" else { XCTFail("Reference lyrics unavailable"); return }
      app.buttons["lyricsProviderClose"].tap()
    }
    let transport = app.buttons["playerTransportToggle"]
    let playbackState = XCTNSPredicateExpectation(
      predicate: NSPredicate(format: "isEnabled == true AND label == %@", paused ? "Play" : "Pause"), object: transport)
    guard XCTWaiter.wait(for: [playbackState], timeout: 15) == .completed else { XCTFail("Unexpected playback state"); return }
    let position = app.sliders["Playback position"]
    if unstarted {
      XCTAssertEqual(Int((position.value as? String ?? "").filter { $0.isNumber }), 0)
    }
    print("TABLET_VERIFIED_PLAY_STATE paused=\(paused) unstarted=\(unstarted) position=\(position.value ?? "")")
    let lyrics = app.buttons["playerLyrics"]
    if let captureEntry {
      print("APP_APPEARANCE_READY " + captureEntry)
      RunLoop.current.run(until: Date().addingTimeInterval(1))
    }
    lyrics.tap()
    let rows = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'lyricRow-'"))
    guard rows.firstMatch.waitForExistence(timeout: 15) else { XCTFail("Reference lyrics are empty"); return }
    let active = rows.matching(NSPredicate(format: "value == 'Current lyric'")).firstMatch
    let viewport = app.scrollViews["lyricsViewport"]
    if paused { RunLoop.current.run(until: Date().addingTimeInterval(1.2)) }
    if !unstarted {
      XCTAssertTrue(active.waitForExistence(timeout: 5))
      XCTAssertTrue(active.frame.intersects(viewport.frame), "The current phrase must be placed inside the viewport before entering")
    }
    let initialActiveY = active.exists ? active.frame.midY : nil
    lyrics.tap()
    let options = XCTMeasureOptions()
    options.iterationCount = 3
    measure(metrics: [XCTHitchMetric(application: app)], options: options) {
      lyrics.tap()
      RunLoop.current.run(until: Date().addingTimeInterval(provider == "BINI_LYRICS" ? 0.9 : 0.6))
      lyrics.tap()
      RunLoop.current.run(until: Date().addingTimeInterval(0.25))
    }
    lyrics.tap()
    if paused { RunLoop.current.run(until: Date().addingTimeInterval(1.2)) }
    if paused, let initialActiveY, active.exists {
      XCTAssertEqual(active.frame.midY, initialActiveY, accuracy: 2,
        "The paused phrase must retain its anchor across reader/lyrics round trips")
    }
    let capture = XCTAttachment(screenshot: app.screenshot())
    capture.name = "Tablet lyrics \(provider) paused=\(paused) zero=\(unstarted)"
    capture.lifetime = .keepAlways
    add(capture)
    print("TABLET_LYRICS_PANEL_METRICS query=\(query) provider=\(provider) paused=\(paused) unstarted=\(unstarted)")
  }

  @MainActor
  func testTabletSearchFromNormalLaunchAcceptsRepeatedQueries() {
    runTabletSearchFromNormalLaunch()
  }

  @MainActor
  private func runTabletSearchFromNormalLaunch() {
    XCUIDevice.shared.orientation = .landscapeLeft
    let app = XCUIApplication()
    app.launchArguments = ["--ui-test-search-input-log", "--ui-test-muted", "-AppleLanguages", "(en)"]
    app.launch()
    let search = app.cells["magnifyingglass"].firstMatch
    XCTAssertTrue(search.waitForExistence(timeout: 10))
    search.tap()
    let field = app.searchFields["Artists, songs, lyrics and more"]
    XCTAssertTrue(field.waitForExistence(timeout: 10))
    func submitQuery(_ query: String) {
      let rect = field.frame
      app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: rect.midX, dy: rect.midY)).tap()
      if let text = field.value as? String, text != field.placeholderValue {
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: text.count))
      }
      field.typeText(query + "\n")
      XCTAssertEqual(field.value as? String, query)
      XCTAssertTrue(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'searchSong-'")).firstMatch.waitForExistence(timeout: 30))
      print("TABLET_NORMAL_LAUNCH_SEARCH query=\(query) input-responsive=true")
    }
    for query in ["Adele", "Dynasty MIIA", "TRINITY Laylow"] { submitQuery(query) }
    let song = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'searchSong-'")).firstMatch
    song.tap()
    let mini = app.otherElements["miniPlayer"].firstMatch
    XCTAssertTrue(mini.waitForExistence(timeout: 10))
    submitQuery("Dynasty MIIA")
    print("TABLET_NORMAL_LAUNCH_SEARCH playback-selected=true input-responsive=true")
    mini.coordinate(withNormalizedOffset: CGVector(dx: 0.35, dy: 0.5)).tap()
    let close = app.buttons["Close player"]
    XCTAssertTrue(close.waitForExistence(timeout: 10))
    close.tap()
    XCTAssertTrue(close.waitForNonExistence(timeout: 5))
    submitQuery("Rolling in the Deep Adele")
    print("TABLET_NORMAL_LAUNCH_SEARCH reader-closed=true input-responsive=true")
  }

  @MainActor
  func testTabletProviderSwitchKeepsLyricsVisibleAcrossPanelRoundTrips() {
    XCUIDevice.shared.orientation = .landscapeLeft
    let app = XCUIApplication()
    app.launchArguments = ["--ui-test-player", "--ui-test-muted", "--ui-test-paused",
      "--ui-test-track-query=H4UNT Baldgirl", "--ui-test-track-artist=Baldgirl",
      "--ui-test-position=21", "-AppleLanguages", "(en)"]
    app.launch()
    XCTAssertTrue(app.staticTexts["H4UNT"].firstMatch.waitForExistence(timeout: 45))
    let more = app.buttons["playerMore"]
    XCTAssertTrue(more.waitForExistence(timeout: 10))
    more.tap()
    let sources = app.buttons["chooseLyricsProvider"]
    XCTAssertTrue(sources.waitForExistence(timeout: 5))
    sources.tap()
    let provider = app.buttons["lyricsProvider-LRCLIB"]
    XCTAssertTrue(app.buttons["lyricsProviderClose"].waitForExistence(timeout: 10))
    for _ in 0..<6 where !provider.exists {
      app.otherElements["lyricsProviderSheet"].collectionViews.firstMatch.swipeUp()
    }
    guard provider.waitForExistence(timeout: 5) else { XCTFail(app.debugDescription); return }
    if provider.isEnabled {
      provider.tap()
      XCTAssertTrue(provider.waitForNonExistence(timeout: 30))
    } else {
      XCTAssertEqual(provider.value as? String, "Current provider")
      app.buttons["lyricsProviderClose"].tap()
    }
    let lyrics = app.buttons["playerLyrics"]
    for pass in 0..<3 {
      lyrics.tap()
      let viewport = app.scrollViews["lyricsViewport"]
      XCTAssertTrue(viewport.waitForExistence(timeout: 5))
      let active = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'lyricRow-' AND value == 'Current lyric'")).firstMatch
      let rows = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'lyricRow-'"))
      XCTAssertTrue(rows.firstMatch.waitForExistence(timeout: 5))
      let deadline = Date().addingTimeInterval(2)
      func hasVisibleText() -> Bool {
        rows.allElementsBoundByIndex.contains { $0.frame.intersects(viewport.frame) }
      }
      while !hasVisibleText() && Date() < deadline {
        RunLoop.current.run(until: Date().addingTimeInterval(0.05))
      }
      XCTAssertTrue(hasVisibleText(), "Changing provider must not retain an offset that leaves every phrase outside the viewport")
      if active.exists { XCTAssertTrue(active.frame.intersects(viewport.frame)) }
      let capture = XCTAttachment(screenshot: app.screenshot())
      capture.name = "H4UNT phrase panel round trip \(pass)"
      capture.lifetime = .keepAlways
      add(capture)
      lyrics.tap()
      XCTAssertTrue(app.buttons["playerMore"].isHittable)
      print("TABLET_PHRASE_TRANSITION pass=\(pass) actual-source=LRCLIB")
    }
    let close = app.buttons["Close player"]
    close.tap()
    XCTAssertTrue(close.waitForNonExistence(timeout: 5))
    let search = app.cells["magnifyingglass"].firstMatch
    let touchable = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isHittable == true"), object: search)
    guard XCTWaiter.wait(for: [touchable], timeout: 5) == .completed else { XCTFail(app.debugDescription); return }
    search.tap()
    let searchField = app.searchFields["Artists, songs, lyrics and more"]
    XCTAssertTrue(searchField.waitForExistence(timeout: 5))
    searchField.tap()
    searchField.typeText("Baldgirl\n")
    XCTAssertEqual(searchField.value as? String, "Baldgirl")
  }

  @MainActor
  func testTabletSearchRemainsTouchableAfterSettingsAndBackgroundReturns() {
    XCUIDevice.shared.orientation = .landscapeLeft
    let app = XCUIApplication()
    app.launchArguments = ["--ui-test-search-transition", "--ui-test-search-input-log", "-AppleLanguages", "(en)"]
    app.launch()
    let search = app.cells["magnifyingglass"].firstMatch
    XCTAssertTrue(search.waitForExistence(timeout: 10))
    search.tap()
    let field = app.searchFields["Artists, songs, lyrics and more"]
    XCTAssertTrue(field.waitForExistence(timeout: 10))
    for pass in 0..<8 {
      field.tap()
      if let text = field.value as? String, text != field.placeholderValue {
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: text.count))
      }
      let query = "Known recording \(pass)"
      field.typeText(query + "\n")
      XCTAssertEqual(field.value as? String, query)
      XCTAssertTrue(app.buttons["searchSong-search-transition-track"].waitForExistence(timeout: 10))
      app.cells["house"].firstMatch.tap()
      let settings = app.buttons["tabletAccountSettings"].firstMatch
      if settings.exists && settings.isHittable {
        settings.tap()
      } else {
        let window = app.windows.firstMatch.frame
        app.coordinate(withNormalizedOffset: .zero).withOffset(
          CGVector(dx: 100, dy: window.height - 52)).tap()
      }
      XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5))
      app.buttons["Done"].tap()
      XCTAssertTrue(app.navigationBars["Settings"].waitForNonExistence(timeout: 5))
      if pass.isMultiple(of: 2) { XCUIDevice.shared.press(.home); app.activate() }
      let searchFrame = search.frame
      print("TABLET_SEARCH_FRAME pass=\(pass) frame=\(searchFrame)")
      app.coordinate(withNormalizedOffset: .zero).withOffset(
        CGVector(dx: searchFrame.midX, dy: searchFrame.midY)).tap()
      guard field.waitForExistence(timeout: 5), field.isHittable else { XCTFail(app.debugDescription); return }
      print("TABLET_SETTINGS_SEARCH_STRESS pass=\(pass) touch-responsive=true")
    }
  }

  @MainActor
  func testTabletAnimatedArtworkSurvivesPaletteAndPanelRoundTrips() {
    XCUIDevice.shared.orientation = .landscapeLeft
    let app = XCUIApplication()
    app.launchArguments = ["--ui-test-player", "--ui-test-paused",
      "--ui-test-track-query=Bring Me To Life Evanescence", "--ui-test-track-artist=Evanescence",
      "-AppleLanguages", "(en)"]
    app.launch()
    let close = app.buttons["Close player"]
    XCTAssertTrue(close.waitForExistence(timeout: 30))
    func waitForArtwork() {
      let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == 'Animated artwork'"), object: close)
      XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 30), .completed)
    }
    waitForArtwork()
    for pass in 0..<3 {
      app.buttons["playerLyrics"].tap()
      XCTAssertTrue(app.scrollViews["lyricsViewport"].waitForExistence(timeout: 10))
      app.buttons["playerLyrics"].tap()
      waitForArtwork()
      app.buttons["playerQueue"].tap()
      app.buttons["playerQueue"].tap()
      waitForArtwork()
      let shot = XCTAttachment(screenshot: app.screenshot())
      shot.name = "iPad animated artwork after panel round trip \(pass)"
      shot.lifetime = .keepAlways
      add(shot)
      print("TABLET_ANIMATED_ARTWORK pass=\(pass) readiness-retained=true")
    }
    close.tap()
    let mini = app.otherElements["miniPlayer"].firstMatch
    XCTAssertTrue(mini.waitForExistence(timeout: 10))
    mini.coordinate(withNormalizedOffset: CGVector(dx: 0.35, dy: 0.5)).tap()
    waitForArtwork()
  }

  @MainActor
  func testTabletRepeatedAlbumZoomReturnsKeepSearchTouchable() {
    XCUIDevice.shared.orientation = .landscapeLeft
    let app = XCUIApplication()
    app.launchArguments = ["--ui-test-search-transition", "--ui-test-search-zoom", "-AppleLanguages", "(en)"]
    app.launch()
    let search = app.cells["magnifyingglass"].firstMatch
    XCTAssertTrue(search.waitForExistence(timeout: 10))
    search.tap()
    let field = app.searchFields["Artists, songs, lyrics and more"]
    XCTAssertTrue(field.waitForExistence(timeout: 10))
    field.tap()
    field.typeText("Known recording\n")
    XCTAssertTrue(app.buttons["searchFilter-Albums"].waitForExistence(timeout: 10))
    app.buttons["searchFilter-Albums"].tap()
    let album = app.descendants(matching: .any).matching(identifier: "browseResult-MPRE-reference-release").firstMatch
    for pass in 0..<8 {
      guard album.waitForExistence(timeout: 10) else { XCTFail(app.debugDescription); return }
      album.tap()
      let track = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Reference song")).firstMatch
      guard track.waitForExistence(timeout: 10) else { XCTFail(app.debugDescription); return }
      let back = app.buttons["BackButton"].firstMatch
      guard back.waitForExistence(timeout: 5) else { XCTFail(app.debugDescription); return }
      let origin = back.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.5))
      let partial = origin.withOffset(CGVector(dx: 140, dy: 0))
      origin.press(forDuration: 0.1, thenDragTo: partial, withVelocity: .slow, thenHoldForDuration: 0.4)
      if back.exists && back.isHittable { back.tap() }
      guard album.waitForExistence(timeout: 5) else { XCTFail(app.debugDescription); return }
      app.buttons["searchFilter-All"].tap()
      XCTAssertTrue(app.buttons["searchSong-search-transition-track"].waitForExistence(timeout: 10))
      app.buttons["searchFilter-Albums"].tap()
      print("TABLET_ALBUM_ZOOM_STRESS pass=\(pass) search-controls-responsive=true")
    }
  }

  @MainActor
  func testTabletCanLeaveLoadingAlbumFromSearch() {
    XCUIDevice.shared.orientation = .landscapeLeft
    let app = XCUIApplication()
    app.launchArguments = ["--ui-test-search-transition", "--ui-test-search-zoom",
      "--ui-test-slow-search-album", "-AppleLanguages", "(en)"]
    app.launch()
    let search = app.cells["magnifyingglass"].firstMatch
    guard search.waitForExistence(timeout: 10) else { XCTFail(app.debugDescription); return }
    search.tap()
    let field = app.searchFields["Artists, songs, lyrics and more"]
    guard field.waitForExistence(timeout: 10) else { XCTFail(app.debugDescription); return }
    field.tap()
    field.typeText("Reference album\n")
    let albums = app.buttons["searchFilter-Albums"]
    guard albums.waitForExistence(timeout: 10) else { XCTFail(app.debugDescription); return }
    albums.tap()
    let album = app.descendants(matching: .any).matching(identifier: "browseResult-MPRE-reference-release").firstMatch
    guard album.waitForExistence(timeout: 10) else { XCTFail(app.debugDescription); return }
    album.tap()
    let loading = app.descendants(matching: .any).matching(identifier: "releasePreviewLoading").firstMatch
    XCTAssertTrue(loading.waitForExistence(timeout: 5))
    let back = app.buttons["BackButton"].firstMatch
    XCTAssertTrue(back.exists && back.isHittable && back.isEnabled)
    back.tap()
    XCTAssertTrue(album.waitForExistence(timeout: 5))
    XCTAssertTrue(field.isHittable)
    XCTAssertEqual(field.value as? String, "Reference album")
  }

  @MainActor
  func testTabletSlowDismissalCanBeCancelledAndCompleted() {
    XCUIDevice.shared.orientation = .landscapeLeft
    let app = XCUIApplication()
    app.launchArguments = ["--ui-test-player", "--ui-test-muted", "--ui-test-adele-reference", "--ui-test-paused",
      "--ui-test-render-trace", "-AppleLanguages", "(en)"]
    app.launch()
    let close = app.buttons["Close player"]
    XCTAssertTrue(close.waitForExistence(timeout: 30))
    let originalWindow = app.windows.firstMatch.frame
    let top = close.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.85))
    let short = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.22))
    top.press(forDuration: 0.1, thenDragTo: short,
      withVelocity: XCUIGestureVelocity(rawValue: 45), thenHoldForDuration: 0.5)
    XCTAssertTrue(close.isHittable)
    let bottom = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.9))
    top.press(forDuration: 0.1, thenDragTo: bottom,
      withVelocity: XCUIGestureVelocity(rawValue: 120), thenHoldForDuration: 0.2)
    XCTAssertTrue(close.waitForNonExistence(timeout: 5))
    XCTAssertEqual(app.windows.firstMatch.frame, originalWindow)
  }

  @MainActor
  func testTabletRealSearchAndPlayerRoundTripsRemainResponsive() {
    XCUIDevice.shared.orientation = .landscapeLeft
    let app = XCUIApplication()
    app.launchArguments = ["--ui-test-player", "--ui-test-paused", "--ui-test-search-input-log", "--ui-test-muted",
      "-AppleLanguages", "(en)"]
    app.launch()
    let close = app.buttons["Close player"]
    XCTAssertTrue(close.waitForExistence(timeout: 30))
    close.tap()
    let searchTab = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "Search")).firstMatch
    XCTAssertTrue(searchTab.waitForExistence(timeout: 10))
    searchTab.tap()
    let field = app.searchFields["Artists, songs, lyrics and more"]
    XCTAssertTrue(field.waitForExistence(timeout: 10))
    let queries: [(query: String, album: String?)] = [
      ("Blinding Lights The Weeknd", nil), ("Dynasty MIIA", nil),
      ("TRINITY Laylow", "TRINITY"), ("Rolling in the Deep Adele", nil),
      ("Discovery Daft Punk", "Discovery"), ("H4UNT Badgirl", nil),
      ("Blinding Lights The Weeknd", nil), ("TRINITY Laylow", "TRINITY"),
    ]
    for (query, albumTitle) in queries {
      field.tap()
      if let text = field.value as? String, text != field.placeholderValue {
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: text.count))
      }
      field.typeText(query + "\n")
      let filter = app.buttons[albumTitle == nil ? "searchFilter-Songs" : "searchFilter-Albums"]
      guard filter.waitForExistence(timeout: 20) else { XCTFail(query); return }
      filter.tap()
      if let albumTitle {
        let release = app.descendants(matching: .any).matching(NSPredicate(
          format: "identifier BEGINSWITH %@ AND label CONTAINS[cd] %@",
          "browseResult-", albumTitle)).firstMatch
        guard release.waitForExistence(timeout: 25) else { XCTFail(query + "\n" + app.debugDescription); return }
        release.tap()
        let track = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "releaseTrack-")).firstMatch
        guard track.waitForExistence(timeout: 25) else { XCTFail("No playable track in " + albumTitle); return }
        let back = app.buttons["BackButton"].firstMatch
        guard back.waitForExistence(timeout: 5) else { XCTFail("Missing album back button"); return }
        back.tap()
        guard field.waitForExistence(timeout: 8), field.isHittable else { XCTFail(app.debugDescription); return }
        XCTAssertEqual(field.value as? String, query)
        print("TABLET_REAL_SEARCH query=\(query) album-and-input-responsive=true")
        continue
      }
      let song = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "searchSong-")).firstMatch
      guard song.waitForExistence(timeout: 30) else { XCTFail(query + "\n" + app.debugDescription); return }
      song.tap()
      let mini = app.otherElements["miniPlayer"].firstMatch
      XCTAssertTrue(mini.waitForExistence(timeout: 10))
      mini.coordinate(withNormalizedOffset: CGVector(dx: 0.35, dy: 0.5)).tap()
      XCTAssertTrue(close.waitForExistence(timeout: 10))
      let top = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2))
      let partial = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.28))
      top.press(forDuration: 0.1, thenDragTo: partial, withVelocity: .slow, thenHoldForDuration: 0.4)
      XCTAssertTrue(close.isHittable)
      close.tap()
      XCTAssertTrue(close.waitForNonExistence(timeout: 5))
      let transport = app.buttons["miniTransportToggle"].firstMatch
      if transport.exists && transport.label == "Pause" { transport.tap() }
      XCTAssertEqual(field.value as? String, query)
      print("TABLET_REAL_SEARCH query=\(query) reader-and-input-responsive=true")
    }
    let capture = XCTAttachment(screenshot: app.screenshot())
    capture.name = "iPad Search after eight live album and player round trips"
    capture.lifetime = .keepAlways
    add(capture)
  }

  @MainActor
  func testTabletRepeatedSearchSubmissionsKeepTouchAndKeyboardResponsive() {
    XCUIDevice.shared.orientation = .landscapeLeft
    let app = XCUIApplication()
    app.launchArguments = ["--ui-test-search-transition", "-AppleLanguages", "(en)"]
    app.launch()
    let searchTab = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "Search")).firstMatch
    XCTAssertTrue(searchTab.waitForExistence(timeout: 10))
    searchTab.tap()
    let field = app.searchFields["Artists, songs, lyrics and more"]
    XCTAssertTrue(field.waitForExistence(timeout: 10))
    for pass in 0..<12 {
      field.tap()
      if let text = field.value as? String, text != field.placeholderValue {
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: text.count))
      }
      field.typeText("Known recording \(pass)\n")
      XCTAssertTrue(app.buttons["searchSong-search-transition-track"].waitForExistence(timeout: 10))
      XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5))
      app.buttons["searchFilter-Albums"].tap()
      guard app.descendants(matching: .any).matching(identifier: "browseResult-reference-release").firstMatch.waitForExistence(timeout: 5) else { XCTFail(app.debugDescription); return }
      app.buttons["searchFilter-All"].tap()
      XCTAssertTrue(app.buttons["searchSong-search-transition-track"].waitForExistence(timeout: 5))
      print("TABLET_SEARCH_STRESS pass=\(pass) input-and-filters-responsive=true")
    }
  }

  @MainActor
  func testTabletPanelFocusSurvivesReopeningAndArtworkDismissal() {
    XCUIDevice.shared.orientation = .landscapeLeft
    let app = XCUIApplication()
    app.launchArguments = ["--ui-test-player", "--ui-test-muted", "--ui-test-adele-reference",
      "--ui-test-position=62", "--ui-test-paused", "-AppleLanguages", "(en)"]
    app.launch()
    let lyrics = app.buttons["playerLyrics"]
    XCTAssertTrue(lyrics.waitForExistence(timeout: 30))
    let repeatButton = app.buttons["playerTabletRepeat"]
    XCTAssertTrue(repeatButton.exists)
    let initialRepeat = repeatButton.value as? String
    repeatButton.press(forDuration: 0.45)
    XCTAssertNotEqual(repeatButton.value as? String, initialRepeat)
    let shuffle = app.buttons["playerTabletShuffle"]
    let initialShuffle = shuffle.value as? String
    shuffle.press(forDuration: 0.45)
    XCTAssertNotEqual(shuffle.value as? String, initialShuffle)
    var focusedID: String?
    for pass in 0..<3 {
      lyrics.tap()
      let viewport = app.scrollViews["lyricsViewport"]
      XCTAssertTrue(viewport.waitForExistence(timeout: 20))
      let current = app.descendants(matching: .any).matching(NSPredicate(
        format: "identifier BEGINSWITH %@ AND value == %@", "lyricRow-", "Current lyric")).firstMatch
      XCTAssertTrue(current.waitForExistence(timeout: 20))
      let placementDeadline = Date().addingTimeInterval(2)
      while !viewport.frame.intersects(current.frame) && Date() < placementDeadline {
        RunLoop.current.run(until: Date().addingTimeInterval(0.05))
      }
      XCTAssertTrue(viewport.frame.intersects(current.frame), "The phrase must enter the viewport after the measured transition")
      if let focusedID { XCTAssertEqual(current.identifier, focusedID) }
      else { focusedID = current.identifier }
      let shot = XCTAttachment(screenshot: app.screenshot())
      shot.name = "iPad retained lyric focus \(pass)"
      shot.lifetime = .keepAlways
      add(shot)
      lyrics.tap()
    }
    let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3))
    let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.95))
    start.press(forDuration: 0.1, thenDragTo: end, withVelocity: .fast, thenHoldForDuration: 0)
    XCTAssertTrue(app.buttons["Close player"].waitForNonExistence(timeout: 8))
  }

  @MainActor
  func testMiniPlayerSurvivesProcessTerminationWithItsPosition() {
    let app = XCUIApplication()
    app.launchArguments = ["--ui-test-browse-menu", "--ui-test-static-artwork", "--ui-test-playback-checkpoint=" + UUID().uuidString,
      "--ui-test-save-playback-checkpoint", "-AppleLanguages", "(en)"]
    app.launch()
    let mini = app.descendants(matching: .any).matching(identifier: "miniPlayer").firstMatch
    XCTAssertTrue(mini.waitForExistence(timeout: 12))
    app.terminate()
    app.launchArguments.removeAll { $0 == "--ui-test-save-playback-checkpoint" }
    app.launch()
    XCTAssertTrue(mini.waitForExistence(timeout: 12))
    mini.tap()
    XCTAssertTrue(app.staticTexts["0:42"].waitForExistence(timeout: 10))
    XCTAssertTrue(app.buttons["playerTransportToggle"].exists)
  }

  @MainActor
  func testTabletCanOpenAnAlbumFromCollectionsAndKeepItThroughRotation() throws {
    let app = XCUIApplication()
    app.launchArguments = ["--ui-test-music-library", "--ui-test-static-artwork", "-AppleLanguages", "(en)"]
    XCUIDevice.shared.orientation = .landscapeLeft
    defer { XCUIDevice.shared.orientation = .portrait }
    app.launch()
    let album = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "libraryAlbum-")).firstMatch
    guard album.waitForExistence(timeout: 20), album.isHittable else {
      XCTFail("No album is available in Collections")
      return
    }
    album.tap()
    let options = app.buttons["release-options"].firstMatch
    XCTAssertTrue(options.waitForExistence(timeout: 10))
    XCUIDevice.shared.orientation = .portrait
    XCTAssertTrue(options.waitForExistence(timeout: 10))
    XCTAssertEqual(app.state, .runningForeground)
  }

  @MainActor
  func testTabletLibraryPlacementKeepsVisibleCollections() {
    XCUIDevice.shared.orientation = .landscapeLeft
    let app = XCUIApplication()
    app.launchArguments = ["--ui-test-music-library", "--ui-test-static-artwork", "-AppleLanguages", "(en)"]
    app.launch()
    let album = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "libraryAlbum-")).firstMatch
    XCTAssertTrue(album.waitForExistence(timeout: 20))
    let originalFrame = album.frame
    let control = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] %@", "sidebar")).firstMatch
    if control.exists {
      control.tap()
      XCTAssertTrue(album.waitForExistence(timeout: 5))
      XCTAssertLessThan(album.frame.minX, originalFrame.minX)
      XCTAssertGreaterThan(album.frame.width, originalFrame.width)
      let toggle = app.buttons["Toggle sidebar"]
      XCTAssertTrue(toggle.exists)
      toggle.tap()
      XCTAssertTrue(app.buttons["Hide Sidebar"].waitForExistence(timeout: 5))
      XCTAssertEqual(album.frame.minX, originalFrame.minX, accuracy: 2)
      XCTAssertEqual(album.frame.width, originalFrame.width, accuracy: 2)
    }
    let shot = XCTAttachment(screenshot: app.screenshot())
    shot.name = "iPad library placement options"
    shot.lifetime = .keepAlways
    add(shot)
  }

  @MainActor
  func testSettingsPresentsGoogleLoginWithoutClosingSettings() {
    let app = XCUIApplication()
    app.launchArguments = ["--ui-test-browse-menu", "-AppleLanguages", "(en)"]
    app.launch()
    let settings = app.buttons.matching(NSPredicate(format: "identifier IN %@",
      ["accountSettings", "tabletAccountSettings"])).firstMatch
    XCTAssertTrue(settings.waitForExistence(timeout: 10))
    settings.tap()
    app.buttons["settings-account"].tap()
    app.buttons["settings-youtube-account"].tap()
    XCTAssertTrue(app.webViews.firstMatch.waitForExistence(timeout: 10))
    XCTAssertTrue(app.webViews.textFields.firstMatch.waitForExistence(timeout: 25))
  }

  @MainActor
  func testGoogleLoginAcceptsSuccessiveCharactersWithoutLosingFocus() {
    let app = XCUIApplication()
    app.launchArguments = ["--ui-test-browse-menu", "--ui-test-youtube-login", "-AppleLanguages", "(en)"]
    app.launch()
    let field = app.webViews.textFields.firstMatch
    XCTAssertTrue(field.waitForExistence(timeout: 25))
    field.tap()
    var expected = ""
    for character in "bitchplaytest" {
      let next = String(character)
      app.typeText(next)
      expected += next
      XCTAssertEqual(field.value as? String, expected)
    }
    let shot = XCTAttachment(screenshot: app.screenshot())
    shot.name = "Google successive keyboard input"
    shot.lifetime = .keepAlways
    add(shot)
    field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: expected.count))
  }

  @MainActor
  func testYouTubeLoginLoadsGoogleSignInWithoutCapturingAGuestSession() {
    let app = XCUIApplication()
    app.launchArguments = ["--ui-test-browse-menu", "--ui-test-youtube-login",
      "-AppleLanguages", "(en)"]
    app.launch()
    XCTAssertTrue(app.webViews.firstMatch.waitForExistence(timeout: 15))
    let email = app.webViews.textFields.firstMatch
    XCTAssertTrue(email.waitForExistence(timeout: 25))
    let screenshot = XCTAttachment(screenshot: app.screenshot())
    screenshot.name = "Google sign in initial page"
    screenshot.lifetime = .keepAlways
    add(screenshot)
    XCTAssertFalse(app.buttons["Continue"].exists)
  }

  @MainActor
  func testHomeUpdateDismissalPersistsAndLinkOpensSafari() {
    let app = XCUIApplication()
    app.launchArguments = ["--ui-test-browse-menu", "--ui-test-release-banner",
      "--ui-test-reset-home-update", "-AppleLanguages", "(fr)"]
    app.launch()
    let link = app.descendants(matching: .any).matching(identifier: "homeUpdateLink").firstMatch
    XCTAssertTrue(link.waitForExistence(timeout: 10))
    let screenshot = XCTAttachment(screenshot: app.screenshot())
    screenshot.name = "Bandeau de mise à jour français"
    screenshot.lifetime = .keepAlways
    add(screenshot)
    link.tap()
    XCTAssertTrue(XCUIApplication(bundleIdentifier: "com.apple.mobilesafari")
      .wait(for: .runningForeground, timeout: 15))
    app.activate()
    app.buttons["homeUpdateDismiss"].tap()
    XCTAssertTrue(link.waitForNonExistence(timeout: 3))
    app.terminate()
    app.launchArguments.removeAll { $0 == "--ui-test-reset-home-update" }
    app.launch()
    XCTAssertTrue(app.staticTexts["Reference releases"].waitForExistence(timeout: 10))
    XCTAssertFalse(app.buttons["homeUpdateDismiss"].exists)
  }

  @MainActor
  func testHomeSupportIsLocalizedAndOpensTheExternalBrowser() {
    let app = XCUIApplication()
    for (language, title, message) in [
      ("fr", "Vous souhaitez me soutenir ?", "Vous pouvez le faire depuis ma page Buymeacoffee !"),
      ("en", "Would you like to support me?", "You can do so on my Buy Me a Coffee page!"),
    ] {
      app.launchArguments = ["--ui-test-browse-menu", "--ui-test-reset-home-support",
        "-AppleLanguages", "(\(language))"]
      app.launch()
      XCTAssertTrue(app.staticTexts[title].waitForExistence(timeout: 10))
      XCTAssertTrue(app.staticTexts[message].waitForExistence(timeout: 10))
      let link = app.descendants(matching: .any).matching(identifier: "homeSupportLink").firstMatch
      XCTAssertTrue(link.waitForExistence(timeout: 5))
      XCTAssertTrue(link.isHittable)
      let screenshot = XCTAttachment(screenshot: app.screenshot())
      screenshot.name = "Home support \(language)"
      screenshot.lifetime = .keepAlways
      add(screenshot)
      if language == "en" {
        link.tap()
        let safari = XCUIApplication(bundleIdentifier: "com.apple.mobilesafari")
        XCTAssertTrue(safari.wait(for: .runningForeground, timeout: 15))
      }
      app.terminate()
    }
  }

  @MainActor
  func testHomeSupportDismissalPersistsAfterRelaunch() {
    let app = XCUIApplication()
    app.launchArguments = ["--ui-test-browse-menu", "--ui-test-reset-home-support",
      "-AppleLanguages", "(en)"]
    app.launch()
    let dismiss = app.buttons["homeSupportDismiss"]
    XCTAssertTrue(dismiss.waitForExistence(timeout: 10))
    dismiss.tap()
    let support = app.descendants(matching: .any).matching(identifier: "homeSupportLink").firstMatch
    XCTAssertTrue(support.waitForNonExistence(timeout: 3))
    XCTAssertTrue(app.staticTexts["Reference releases"].exists)
    app.terminate()
    app.launchArguments.removeAll { $0 == "--ui-test-reset-home-support" }
    app.launch()
    XCTAssertTrue(app.staticTexts["Reference releases"].waitForExistence(timeout: 10))
    XCTAssertFalse(app.buttons["homeSupportDismiss"].exists)
    XCTAssertFalse(support.exists)
  }

  @MainActor
  func testQueueModePressesKeepStateAndTransportHitTargetsWhileAnimating() {
    let app = XCUIApplication()
    app.launchArguments = ["--ui-test-player", "--ui-test-queue", "--ui-test-paused",
      "--ui-test-music-library", "--ui-test-static-artwork", "-AppleLanguages", "(en)"]
    app.launch()
    let shuffle = app.buttons["queue-shuffle"]
    XCTAssertTrue(shuffle.waitForExistence(timeout: 25))
    XCTAssertFalse(shuffle.isSelected)
    shuffle.press(forDuration: 0.25)
    XCTAssertTrue(shuffle.isSelected)
    let repeatAll = app.buttons["queue-repeat"]
    repeatAll.press(forDuration: 0.25)
    XCTAssertTrue(repeatAll.isSelected)
    repeatAll.tap()
    let repeatOne = app.buttons["queue-repeat.1"]
    XCTAssertTrue(repeatOne.waitForExistence(timeout: 3))
    XCTAssertTrue(repeatOne.isSelected)
    repeatOne.tap()
    XCTAssertTrue(repeatAll.waitForExistence(timeout: 3))
    XCTAssertFalse(repeatAll.isSelected)
    let transport = app.buttons["playerTransportToggle"]
    XCTAssertTrue(transport.waitForExistence(timeout: 10))
    let initial = transport.frame
    let ready = NSPredicate(format: "enabled == true AND label == %@", "Play")
    XCTAssertTrue(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: ready, object: transport)], timeout: 20) == .completed)
    transport.press(forDuration: 0.25)
    XCTAssertTrue(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", "Pause"), object: transport)], timeout: 5) == .completed)
    transport.tap()
    XCTAssertTrue(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: ready, object: transport)], timeout: 5) == .completed)
    XCTAssertEqual(transport.frame.width, initial.width, accuracy: 1)
    XCTAssertEqual(transport.frame.midX, initial.midX, accuracy: 1)
    let capture = XCTAttachment(screenshot: app.screenshot())
    capture.name = "Queue buttons after press and native symbol transitions"
    capture.lifetime = .keepAlways; add(capture)
  }
  @MainActor
  func testDownloadingEntireLibraryRequiresConfirmationAndCancelStartsNothing() {
    let app = XCUIApplication()
    app.launchArguments = ["--ui-test-music-library", "-AppleLanguages", "(en)"]
    app.launch()
    let options = app.buttons["Library options"]
    XCTAssertTrue(options.waitForExistence(timeout: 10)); options.tap()
    app.buttons["download-entire-library"].tap()
    let warning = app.alerts["Download Entire Library?"]
    XCTAssertTrue(warning.waitForExistence(timeout: 5))
    XCTAssertTrue(warning.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "storage, data and battery")).firstMatch.exists)
    XCTAssertTrue(warning.buttons["confirm-download-entire-library"].exists)
    let capture = XCTAttachment(screenshot: app.screenshot())
    capture.name = "Library download native warning before any transfer"
    capture.lifetime = .keepAlways; add(capture)
    warning.buttons["Cancel"].tap()
    options.tap()
    XCTAssertTrue(app.buttons["download-entire-library"].exists)
    XCTAssertFalse(app.buttons["Downloading library"].exists)
  }
  @MainActor
  func testLibraryRootMenuCreatesAPlaylistAndEditsSectionsWithoutRemovingMusic() {
    auditLibraryRootSections(light: true)
  }
  @MainActor
  func testLibraryRootSectionEditingWorksInDarkMode() {
    auditLibraryRootSections(light: false)
  }
  @MainActor
  private func auditLibraryRootSections(light: Bool) {
    let app = XCUIApplication()
    app.launchArguments = ["--ui-test-music-library", "-AppleLanguages", "(en)"]
    if light { app.launchArguments.append("--ui-test-light") }
    app.launch()
    let options = app.buttons["Library options"]
    XCTAssertTrue(options.waitForExistence(timeout: 10)); options.tap()
    XCTAssertTrue(app.buttons["New Playlist"].waitForExistence(timeout: 5))
    let menu = XCTAttachment(screenshot: app.screenshot())
    menu.name = "Library root native menu"; menu.lifetime = .keepAlways; add(menu)
    app.buttons["New Playlist"].tap()
    let name = app.textFields["newLibraryPlaylistName"]
    let multilineName = app.textViews["newLibraryPlaylistName"]
    let nameField = name.waitForExistence(timeout: 3) ? name : multilineName
    guard nameField.waitForExistence(timeout: 5) else { XCTFail(app.debugDescription); return }
    nameField.tap(); nameField.typeText("Root menu playlist")
    app.buttons["playlist-editor-save"].tap()
    XCTAssertTrue(options.waitForExistence(timeout: 5)); options.tap()
    app.buttons["Edit Sections"].tap()
    let songs = app.descendants(matching: .any).matching(identifier: "librarySection-songs").firstMatch
    guard songs.waitForExistence(timeout: 5) else { XCTFail(app.debugDescription); return }
    let editor = XCTAttachment(screenshot: app.screenshot())
    editor.name = "Library sections native selection and reorder controls"
    editor.lifetime = .keepAlways; add(editor)
    songs.tap()
    app.buttons["librarySectionsDone"].tap()
    XCTAssertTrue(app.buttons["Albums"].waitForExistence(timeout: 5))
    XCTAssertFalse(app.buttons["Songs"].exists)
    app.buttons["Albums"].tap()
    XCTAssertTrue(app.buttons["libraryAlbums-browse:library-release-3"].waitForExistence(timeout: 5))
    app.buttons["BackButton"].tap()
    options.tap(); app.buttons["Edit Sections"].tap()
    XCTAssertTrue(songs.waitForExistence(timeout: 5)); songs.tap()
    let hierarchy = XCTAttachment(string: app.debugDescription)
    hierarchy.name = "Library section reorder hierarchy"; hierarchy.lifetime = .keepAlways; add(hierarchy)
    let handle = app.buttons["Reorder Songs"]
    XCTAssertTrue(handle.exists)
    handle.press(forDuration: 1, thenDragTo: app.buttons["Reorder Artists"], withVelocity: .slow, thenHoldForDuration: 0.3)
    app.buttons["librarySectionsDone"].tap()
    XCTAssertTrue(app.buttons["Songs"].waitForExistence(timeout: 5))
    XCTAssertLessThan(app.buttons["Songs"].frame.midY, app.buttons["Artists"].frame.midY)
    let restored = XCTAttachment(screenshot: app.screenshot())
    restored.name = "Library restored and reordered \(light ? "light" : "dark")"
    restored.lifetime = .keepAlways; add(restored)
    app.buttons["Playlists"].tap()
    XCTAssertTrue(app.staticTexts["Root menu playlist"].waitForExistence(timeout: 5))
    XCTAssertTrue(app.staticTexts["Reference Playlist"].exists)
  }

  @MainActor
  func testImportedLibraryStaysResponsiveInLightMode() throws { try auditImportedLibrary(light: true) }
  @MainActor
  func testImportedLibraryStaysResponsiveInDarkMode() throws { try auditImportedLibrary(light: false) }

  @MainActor
  private func auditImportedLibrary(light: Bool) throws {
    guard let fixture = ProcessInfo.processInfo.environment["BITCHPLAY_TEST_LIBRARY_FILE"] else {
      throw XCTSkip("Set BITCHPLAY_TEST_LIBRARY_FILE to run this test")
    }
      let app = XCUIApplication()
      app.launchArguments = ["--ui-test-music-library", "-AppleLanguages", "(en)",
        "--ui-test-performance-library-file=" + fixture]
      if light { app.launchArguments.append("--ui-test-light") }
      app.launch()
      XCTAssertTrue(app.buttons["Songs"].waitForExistence(timeout: 10))
      let started = ContinuousClock.now
      do {
        for cycle in 0..<3 {
          app.buttons["Songs"].tap()
          guard app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "libraryTrack-")).firstMatch.waitForExistence(timeout: 5) else {
            XCTFail("Imported songs are missing: " + app.debugDescription); return
          }
          for _ in 0..<4 { app.swipeUp(velocity: .fast) }
          for _ in 0..<4 { app.swipeDown(velocity: .fast) }
          app.buttons["BackButton"].tap()
          XCTAssertTrue(app.buttons["Albums"].waitForExistence(timeout: 5))
          app.buttons["Albums"].tap()
          guard app.navigationBars["Albums"].waitForExistence(timeout: 5) else {
            XCTFail("Imported albums are missing: " + app.debugDescription); return
          }
          for _ in 0..<3 { app.swipeUp(velocity: .fast) }
          for _ in 0..<3 { app.swipeDown(velocity: .fast) }
          let capture = XCTAttachment(screenshot: app.screenshot())
          capture.name = "Imported library \(light ? "light" : "dark") cycle \(cycle + 1)"
          capture.lifetime = .keepAlways; add(capture)
          app.buttons["BackButton"].tap()
          XCTAssertTrue(app.buttons["Songs"].waitForExistence(timeout: 5))
        }
      }
      let timing = XCTAttachment(string: "Three navigation cycles, \(light ? "light" : "dark"): \(started.duration(to: .now))")
      timing.name = "Library stress duration"; timing.lifetime = .keepAlways; add(timing)
      app.terminate()
  }
  @MainActor
  func testActualLibraryFileImportsAfterLeavingSettingsAndBackgroundingTheApp() throws {
    guard let fixture = ProcessInfo.processInfo.environment["BITCHPLAY_TEST_LIBRARY_FILE"] else {
      throw XCTSkip("Set BITCHPLAY_TEST_LIBRARY_FILE to run this test")
    }
    let app = XCUIApplication()
    app.launchArguments = ["--ui-test-local-library", "--ui-test-light", "-AppleLanguages", "(en)",
      "--ui-test-library-transfer-file=" + fixture]
    app.launch()
    let settings = app.descendants(matching: .any).matching(identifier: "accountSettings").firstMatch
    XCTAssertTrue(settings.waitForExistence(timeout: 10)); settings.tap()
    let search = app.searchFields["Search settings"]
    XCTAssertTrue(search.waitForExistence(timeout: 5)); search.tap(); search.typeText("import\n")
    let transfer = app.buttons["settings-libraryTransfer"]
    XCTAssertTrue(transfer.waitForExistence(timeout: 5)); transfer.tap()
    let confirm = app.buttons["library-import-confirm"]
    guard confirm.waitForExistence(timeout: 15) else { XCTFail(app.debugDescription); return }
    let review = XCTAttachment(screenshot: app.screenshot())
    review.name = "Actual Apple Music library with playlists, ready to import"
    review.lifetime = .keepAlways; add(review)
    confirm.tap()
    let progress = app.descendants(matching: .any).matching(NSPredicate(format:
      "identifier BEGINSWITH %@ OR identifier == %@", "library-import-progress", "library-import-complete")).firstMatch
    XCTAssertTrue(progress.waitForExistence(timeout: 10))
    let running = XCTAttachment(screenshot: app.screenshot())
    running.name = "Prepared library file reports progress or completion"
    running.lifetime = .keepAlways; add(running)
    app.buttons["BackButton"].tap()
    XCTAssertTrue(transfer.waitForExistence(timeout: 5))
    XCUIDevice.shared.press(.home)
    let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
    XCTAssertTrue(springboard.wait(for: .runningForeground, timeout: 5))
    XCTAssertTrue(springboard.icons.firstMatch.waitForExistence(timeout: 5))
    let background = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
    background.name = "App leaves the foreground after library import starts"
    background.lifetime = .keepAlways; add(background)
    app.activate()
    XCTAssertTrue(app.wait(for: .runningForeground, timeout: 5))
    let reopenedTransfer = app.buttons["settings-libraryTransfer"]
    let foregroundReady = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isHittable == true"), object: reopenedTransfer)
    XCTAssertEqual(XCTWaiter.wait(for: [foregroundReady], timeout: 5), .completed)
    reopenedTransfer.tap()
    let export = app.buttons["library-export"]
    if !export.waitForExistence(timeout: 5), reopenedTransfer.exists {
      reopenedTransfer.tap()
    }
    guard export.waitForExistence(timeout: 5), export.isHittable else {
      XCTFail("The import page did not reopen after foregrounding: " + app.debugDescription)
      return
    }
    XCTAssertTrue(confirm.waitForNonExistence(timeout: 5))
    let systemProgress = app.descendants(matching: .any).matching(identifier: "library-import-progress-system").firstMatch
    let nativeEvidence = XCTAttachment(string: "Native continued processing handler admitted: \(systemProgress.waitForExistence(timeout: 5))")
    nativeEvidence.name = "Native background task admission"
    nativeEvidence.lifetime = .keepAlways; add(nativeEvidence)
    let imported = app.staticTexts["Library imported"].firstMatch
    if !imported.waitForExistence(timeout: 5) { app.swipeUp() }
    guard imported.waitForExistence(timeout: 10) else {
      XCTFail("Import completion is missing: " + app.debugDescription); return
    }
    if !imported.isHittable { app.swipeUp() }
    XCTAssertTrue(imported.isHittable)
    let finished = XCTAttachment(screenshot: app.screenshot())
    finished.name = "Actual library import finished after leaving its page"
    finished.lifetime = .keepAlways; add(finished)
  }

  @MainActor
  func testLibraryTransferUsesNativeFilePickersAndCancellationReturnsToSettings() {
    let app = XCUIApplication()
    app.launchArguments = ["--ui-test-music-library", "--ui-test-light", "-AppleLanguages", "(en)"]
    app.launch()
    let settings = app.descendants(matching: .any).matching(identifier: "accountSettings").firstMatch
    XCTAssertTrue(settings.waitForExistence(timeout: 10))
    settings.tap()
    let search = app.searchFields["Search settings"]
    XCTAssertTrue(search.waitForExistence(timeout: 5))
    search.tap(); search.typeText("import\n")
    let transfer = app.buttons["settings-libraryTransfer"]
    XCTAssertTrue(transfer.waitForExistence(timeout: 5))
    transfer.tap()
    let export = app.buttons["library-export"]
    let imported = app.buttons["library-import"]
    XCTAssertTrue(export.waitForExistence(timeout: 5)); XCTAssertTrue(imported.exists)
    let capture = XCTAttachment(screenshot: app.screenshot())
    capture.name = "Library import and export settings"
    capture.lifetime = .keepAlways; add(capture)
    export.tap()
    let picker = app.descendants(matching: .any).matching(identifier: "Browse View (Picker)").firstMatch
    guard picker.waitForExistence(timeout: 15) else { XCTFail(app.debugDescription); return }
    let pickerCapture = XCTAttachment(screenshot: app.screenshot())
    pickerCapture.name = "Native library export file picker"
    pickerCapture.lifetime = .keepAlways; add(pickerCapture)
    app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.1))
      .press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.9)))
    XCTAssertTrue(picker.waitForNonExistence(timeout: 5))
    XCTAssertTrue(export.isHittable)
    XCTAssertFalse(app.alerts["Library transfer failed"].exists)
    imported.tap()
    let cancel = app.navigationBars.buttons["Cancel"].firstMatch
    guard cancel.waitForExistence(timeout: 10) else { XCTFail(app.debugDescription); return }
    cancel.tap()
    XCTAssertTrue(cancel.waitForNonExistence(timeout: 5))
    XCTAssertTrue(export.isHittable)
    XCTAssertFalse(app.alerts["Library transfer failed"].exists)
    app.buttons["BackButton"].tap()
    XCTAssertTrue(transfer.waitForExistence(timeout: 5))
    XCTAssertEqual(search.value as? String, "import")
  }

  @MainActor
  func testSelectingAJSONFromFilesOpensReview() throws {
    guard XCUIApplication(bundleIdentifier: "com.music.bitchplay.importfixture").state != .unknown else {
      throw XCTSkip("Install the simulator document provider fixture before running this test")
    }
    let app = XCUIApplication()
    app.launchArguments = ["--ui-test-music-library", "--ui-test-light", "-AppleLanguages", "(en)"]
    app.launch()
    let settings = app.descendants(matching: .any).matching(identifier: "accountSettings").firstMatch
    XCTAssertTrue(settings.waitForExistence(timeout: 10)); settings.tap()
    let search = app.searchFields["Search settings"]
    XCTAssertTrue(search.waitForExistence(timeout: 5)); search.tap(); search.typeText("import\n")
    let transfer = app.buttons["settings-libraryTransfer"]
    XCTAssertTrue(transfer.waitForExistence(timeout: 5)); transfer.tap()
    app.buttons["library-import"].tap()

    let browse = app.buttons["Browse"].firstMatch
    guard browse.waitForExistence(timeout: 10) else { XCTFail(app.debugDescription); return }
    browse.tap()
    let local = app.staticTexts["On My iPhone"].firstMatch
    guard local.waitForExistence(timeout: 5) else { XCTFail(app.debugDescription); return }
    local.tap()
    let folder = app.staticTexts["Import Fixtures"].firstMatch
    guard folder.waitForExistence(timeout: 5) else { XCTFail(app.debugDescription); return }
    folder.tap()
    let file = app.cells.matching(NSPredicate(format: "label BEGINSWITH %@", "BitchPlay-Import-Validation")).firstMatch
    guard file.waitForExistence(timeout: 5) else { XCTFail(app.debugDescription); return }
    file.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.25)).tap()

    let review = app.buttons["library-import-confirm"]
    guard review.waitForExistence(timeout: 10) else { XCTFail(app.debugDescription); return }
    review.tap()
    XCTAssertTrue(app.staticTexts["Library imported"].firstMatch.waitForExistence(timeout: 10))
  }

  @MainActor
  func testImportedArtistAndAlbumUseTheNativeLibraryPagesAndKeepTheirOwnTracks() {
    let app = XCUIApplication()
    app.launchArguments = ["--ui-test-local-library", "--ui-test-music-library", "--ui-test-light", "-AppleLanguages", "(en)"]
    app.launch()
    openLocalMusic(app)
    XCTAssertFalse(app.searchFields["Search local music"].exists)
    app.buttons["importedFolder-Artists"].tap()
    let listCapture = XCTAttachment(screenshot: app.screenshot())
    listCapture.name = "Imported artists native list"
    listCapture.lifetime = .keepAlways; add(listCapture)
    let artist = app.buttons.matching(NSPredicate(format:
      "identifier BEGINSWITH %@ AND label CONTAINS %@", "libraryArtist-", "Reference Artist")).firstMatch
    guard artist.waitForExistence(timeout: 5) else {
      XCTFail("Imported artist list missing: " + app.debugDescription)
      return
    }
    artist.tap()
    XCTAssertTrue(app.buttons["Artist options"].waitForExistence(timeout: 5))
    XCTAssertFalse(app.buttons["Collection options"].exists)
    let album = app.buttons.matching(NSPredicate(format:
      "identifier BEGINSWITH %@ AND label CONTAINS %@", "libraryArtistAlbum-", "Reference Album")).firstMatch
    XCTAssertTrue(album.waitForExistence(timeout: 5))
    let artistCapture = XCTAttachment(screenshot: app.screenshot())
    artistCapture.name = "Imported artist uses the native library artist page"
    artistCapture.lifetime = .keepAlways; add(artistCapture)
    album.tap()
    XCTAssertTrue(app.buttons["release-options"].waitForExistence(timeout: 5))
    XCTAssertTrue(app.buttons["songOptions-local-audit-one"].exists)
    XCTAssertTrue(app.buttons["songOptions-local-audit-two"].exists)
    XCTAssertFalse(app.buttons["songOptions-local-audit-other"].exists)
    XCTAssertFalse(app.staticTexts["Track 1"].exists)
    let albumCapture = XCTAttachment(screenshot: app.screenshot())
    albumCapture.name = "Imported album keeps only its two local tracks"
    albumCapture.lifetime = .keepAlways; add(albumCapture)
    app.buttons["BackButton"].tap()
    XCTAssertTrue(app.buttons["Artist options"].waitForExistence(timeout: 5))
    app.buttons["BackButton"].tap()
    XCTAssertTrue(artist.waitForExistence(timeout: 5))
    app.buttons["BackButton"].tap()
    XCTAssertTrue(app.buttons["importedFolder-Songs"].waitForExistence(timeout: 5))
    XCTAssertTrue(app.buttons["Import"].exists)
    app.buttons["importedFolder-Songs"].tap()
    XCTAssertTrue(app.buttons["songOptions-local-audit-other"].waitForExistence(timeout: 5))
    XCTAssertFalse(app.staticTexts["Track 1"].exists)
  }

  @MainActor
  func testImportedAlbumAlreadyBelongsToTheLibraryWithoutAnotherAddButton() {
    let app = XCUIApplication()
    app.launchArguments = ["--ui-test-local-library", "--ui-test-light", "-AppleLanguages", "(en)"]
    app.launch()
    let album = app.buttons.matching(NSPredicate(format:
      "identifier BEGINSWITH %@ AND label BEGINSWITH %@", "libraryAlbum-", "Reference Album")).firstMatch
    XCTAssertTrue(album.waitForExistence(timeout: 10))
    album.tap()
    let options = app.buttons["release-options"]
    XCTAssertTrue(options.waitForExistence(timeout: 5))
    XCTAssertFalse(app.buttons["Add album to Library"].exists)
    options.tap()
    XCTAssertTrue(app.buttons["Pin Album"].waitForExistence(timeout: 5))
    XCTAssertFalse(app.buttons["Add to Library"].exists)
    let capture = XCTAttachment(screenshot: app.screenshot())
    capture.name = "Imported album is already in the library"
    capture.lifetime = .keepAlways; add(capture)
  }

  @MainActor
  func testLegacyPlaylistPinSharesAlbumRowsOpensItsPlaylistAndKeepsItsTapAction() {
    let app = XCUIApplication()
    app.launchArguments = ["--ui-test-music-library", "--ui-test-pinned-albums",
      "--ui-test-pinned-playlists", "--ui-test-light", "-AppleLanguages", "(en)"]
    app.launch()
    let pin = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "libraryPin-playlist:local:")).firstMatch
    XCTAssertTrue(pin.waitForExistence(timeout: 10))
    let album = app.buttons["libraryPin-browse:library-release-0"]
    XCTAssertTrue(album.exists)
    XCTAssertEqual(pin.frame.minY, album.frame.minY, accuracy: 1, "The last album and playlist share the second row")
    XCTAssertEqual((pin.frame.midX + album.frame.midX) / 2, app.frame.midX, accuracy: 1)
    XCTAssertEqual(pin.value as? String, "View playlist")
    let initial = XCTAttachment(screenshot: app.screenshot())
    initial.name = "Albums and legacy playlist share the native pin grid"
    initial.lifetime = .keepAlways; add(initial)
    pin.tap()
    XCTAssertTrue(app.buttons["release-options"].waitForExistence(timeout: 5))
    XCTAssertTrue(app.staticTexts["Reference Playlist"].exists)
    app.navigationBars.buttons.firstMatch.tap()
    XCTAssertTrue(pin.waitForExistence(timeout: 5))
    pin.press(forDuration: 0.7)
    app.buttons["libraryPinTapAction"].tap()
    let play = app.buttons["Play"].firstMatch
    XCTAssertTrue(play.waitForExistence(timeout: 5)); play.tap()
    XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(
      predicate: NSPredicate(format: "value == %@", "Play"), object: pin)], timeout: 5), .completed)
    pin.tap()
    let mini = app.descendants(matching: .any).matching(identifier: "miniPlayer").firstMatch
    XCTAssertTrue(mini.waitForExistence(timeout: 5))
    XCTAssertTrue(mini.staticTexts["Reference Artist"].exists)
    mini.coordinate(withNormalizedOffset: CGVector(dx: 0.35, dy: 0.5)).tap()
    XCTAssertTrue(app.buttons["Close player"].waitForExistence(timeout: 5))
    XCTAssertTrue(app.staticTexts["Track 1"].exists)
    app.buttons["Close player"].tap()
    XCTAssertTrue(pin.waitForExistence(timeout: 5))
    pin.press(forDuration: 0.7)
    app.buttons["Unpin Playlist"].tap()
    XCTAssertTrue(pin.waitForNonExistence(timeout: 5))
    XCTAssertTrue(album.exists)
    app.buttons["Playlists"].tap()
    XCTAssertTrue(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "libraryPlaylist-local:")).firstMatch.waitForExistence(timeout: 5))
  }

  @MainActor
  func testReleaseDownloadProgressCanCancelCompleteAndRemoveOnlyFiles() {
    verifyReleaseDownloadProgress(light: true)
  }

  @MainActor
  func testReleaseDownloadProgressAndRemovalWorkInDarkMode() {
    verifyReleaseDownloadProgress(light: false)
  }

  @MainActor
  private func verifyReleaseDownloadProgress(light: Bool) {
    let app = XCUIApplication()
    app.launchArguments = ["--ui-test-music-library", "--ui-test-download-progress", "-AppleLanguages", "(en)"]
    if light { app.launchArguments.append("--ui-test-light") }
    app.launch()
    let album = app.buttons["libraryAlbum-browse:library-release-3"]
    XCTAssertTrue(album.waitForExistence(timeout: 10)); album.tap()
    let control = app.buttons["collectionDownload-library-release-3"]
    XCTAssertTrue(control.waitForExistence(timeout: 10))
    XCTAssertEqual(control.label, "Download album")
    control.tap()
    let cancel = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", "Cancel download"), object: control)
    XCTAssertEqual(XCTWaiter.wait(for: [cancel], timeout: 5), .completed)
    var shot = XCTAttachment(screenshot: app.screenshot())
    shot.name = "Release download ring and track progress"; shot.lifetime = .keepAlways; add(shot)
    control.tap()
    let stopped = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", "Download album"), object: control)
    XCTAssertEqual(XCTWaiter.wait(for: [stopped], timeout: 5), .completed)
    XCTAssertFalse(app.descendants(matching: .any)["appFeedbackNotice"].exists)
    control.tap()
    let complete = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", "Remove Download"), object: control)
    XCTAssertEqual(XCTWaiter.wait(for: [complete], timeout: 40), .completed)
    XCTAssertEqual(app.images.matching(identifier: "songDownload-library-audit-3-0").count, 1)
    shot = XCTAttachment(screenshot: app.screenshot())
    shot.name = "Release download checkmark and saved tracks"; shot.lifetime = .keepAlways; add(shot)
    control.tap()
    XCTAssertTrue(app.buttons["Only Remove Download"].waitForExistence(timeout: 5))
    XCTAssertTrue(app.buttons["Delete from Library"].exists)
    shot = XCTAttachment(screenshot: app.screenshot())
    shot.name = "Native download removal choices"; shot.lifetime = .keepAlways; add(shot)
    app.buttons["Cancel"].tap()
    XCTAssertEqual(control.label, "Remove Download")
    control.tap(); app.buttons["Only Remove Download"].tap()
    let removed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", "Download album"), object: control)
    XCTAssertEqual(XCTWaiter.wait(for: [removed], timeout: 5), .completed)
    XCTAssertTrue(app.staticTexts["Track 1"].exists, "Removing downloads must keep the library album and its songs")
    XCTAssertFalse(app.images.matching(identifier: "songDownload-library-audit-3-0").firstMatch.exists)
  }

  @MainActor
  func testAudioEffectsPitchAndSpeedPersistAfterTerminatingAndRelaunchingTheApp() {
    let app = XCUIApplication()
    app.launchArguments = ["--ui-test-music-library", "--ui-test-sound-preferences=sound-ui-" + UUID().uuidString,
      "--ui-test-reset-sound-preferences", "-AppleLanguages", "(en)"]
    func openAudioSettings() {
      let settings = app.descendants(matching: .any).matching(identifier: "accountSettings").firstMatch
      XCTAssertTrue(settings.waitForExistence(timeout: 10)); settings.tap()
      let search = app.searchFields["Search settings"]
      XCTAssertTrue(search.waitForExistence(timeout: 5)); search.tap(); search.typeText("musicplay\n")
      app.buttons["settings-audioEffects"].tap()
      XCTAssertTrue(app.navigationBars["Audio effects"].waitForExistence(timeout: 5))
    }
    app.launch(); openAudioSettings()
    let speed = app.sliders["settings-speed"], pitch = app.sliders["settings-pitch"]
    speed.adjust(toNormalizedSliderPosition: 2.0 / 3)
    pitch.adjust(toNormalizedSliderPosition: 0.625)
    let effect = app.switches["settings-effect-reverb"]
    if effect.value as? String != "1" { effect.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap() }
    let savedSpeed = speed.value as? String, savedPitch = pitch.value as? String
    XCTAssertEqual(savedSpeed, "1.5×")
    XCTAssertTrue(savedPitch?.hasPrefix("+") == true, "The test must save a non-neutral pitch before relaunch")
    XCTAssertEqual(effect.value as? String, "1")
    app.terminate()
    app.launchArguments.removeAll { $0 == "--ui-test-reset-sound-preferences" }
    app.launch(); openAudioSettings()
    XCTAssertEqual(speed.value as? String, savedSpeed)
    XCTAssertEqual(pitch.value as? String, savedPitch)
    XCTAssertEqual(effect.value as? String, "1")
    let shot = XCTAttachment(screenshot: app.screenshot())
    shot.name = "Audio settings restored after process termination"; shot.lifetime = .keepAlways; add(shot)
  }

  @MainActor
  func testStartingAnAlbumDownloadDoesNotInterruptBrowsingWithAToast() {
    let app = XCUIApplication()
    app.launchArguments = ["--ui-test-music-library", "--ui-test-light", "-AppleLanguages", "(en)"]
    app.launch()
    let album = app.buttons["libraryAlbum-browse:library-release-3"]
    XCTAssertTrue(album.waitForExistence(timeout: 10)); album.press(forDuration: 0.7)
    XCTAssertTrue(app.buttons["Download"].waitForExistence(timeout: 5))
    app.buttons["Download"].tap()
    let notice = app.descendants(matching: .any).matching(identifier: "appFeedbackNotice").firstMatch
    XCTAssertFalse(notice.exists, "Download progress belongs to the download controls, not a library toast")
    let shot = XCTAttachment(screenshot: app.screenshot())
    shot.name = "Album download preserves browsing without a library toast"
    shot.lifetime = .keepAlways; add(shot)
    XCTAssertTrue(app.buttons["Playlists"].exists)
    XCTAssertFalse(app.buttons["Cancel download"].exists, "A toast must not block browsing")
  }

  @MainActor
  func testPinnedAlbumRowsStayCenteredAndRemoveOnlyTheChosenPin() {
    let app = XCUIApplication()
    app.launchArguments = ["--ui-test-music-library", "--ui-test-pinned-albums", "--ui-test-light", "-AppleLanguages", "(en)"]
    app.launch()
    let first = app.buttons["libraryPin-browse:library-release-3"]
    let second = app.buttons["libraryPin-browse:library-release-2"]
    let third = app.buttons["libraryPin-browse:library-release-1"]
    let fourth = app.buttons["libraryPin-browse:library-release-0"]
    XCTAssertTrue(fourth.waitForExistence(timeout: 10))
    XCTAssertEqual(first.frame.minY, second.frame.minY, accuracy: 2)
    XCTAssertEqual(first.frame.minY, third.frame.minY, accuracy: 2)
    XCTAssertGreaterThan(fourth.frame.minY, first.frame.maxY)
    XCTAssertEqual(fourth.frame.midX, app.frame.midX, accuracy: 3)
    let shot = XCTAttachment(screenshot: app.screenshot())
    shot.name = "Four album pins in centered rows"
    shot.lifetime = .keepAlways; add(shot)
    second.press(forDuration: 0.7)
    app.buttons["libraryPinToggle-browse:library-release-2"].tap()
    XCTAssertTrue(second.waitForNonExistence(timeout: 5))
    XCTAssertTrue(first.exists); XCTAssertTrue(third.exists); XCTAssertTrue(fourth.exists)
    XCTAssertEqual(first.frame.minY, fourth.frame.minY, accuracy: 2)
    XCTAssertTrue(app.buttons["Albums"].exists)
  }

  @MainActor
  func testLibraryAlbumPinOpensTheSavedAlbumAndKeepsItsTapAction() {
    let app = XCUIApplication()
    app.launchArguments = ["--ui-test-music-library", "--ui-test-light", "-AppleLanguages", "(en)"]
    app.launch()
    let id = "browse:library-release-3"
    let album = app.buttons["libraryAlbum-" + id]
    XCTAssertTrue(album.waitForExistence(timeout: 10))
    album.press(forDuration: 0.7)
    let pinControl = app.buttons["libraryPinToggle-" + id]
    XCTAssertTrue(pinControl.waitForExistence(timeout: 5))
    XCTAssertEqual(pinControl.label, "Pin Album")
    pinControl.tap()
    let pin = app.buttons["libraryPin-" + id]
    XCTAssertTrue(pin.waitForExistence(timeout: 5))
    XCTAssertEqual(pin.value as? String, "View album")
    XCTAssertEqual(pin.frame.midX, app.frame.midX, accuracy: 3)
    let capture = XCTAttachment(screenshot: app.screenshot())
    capture.name = "Pinned album centered above library folders in light mode"
    capture.lifetime = .keepAlways; add(capture)
    pin.tap()
    XCTAssertTrue(app.buttons["release-options"].waitForExistence(timeout: 5))
    XCTAssertTrue(app.buttons["songOptions-library-audit-3-0"].exists)
    app.buttons["release-options"].tap()
    XCTAssertTrue(pinControl.waitForExistence(timeout: 5))
    XCTAssertEqual(pinControl.label, "Unpin Album")
    app.buttons["Add to playlist"].tap()
    XCTAssertTrue(app.navigationBars["Add to Playlist"].waitForExistence(timeout: 5))
    app.buttons["Reference Playlist"].tap()
    XCTAssertTrue(app.navigationBars["Add to Playlist"].waitForNonExistence(timeout: 5))
    app.navigationBars.buttons.element(boundBy: 0).tap()
    XCTAssertTrue(pin.waitForExistence(timeout: 5))
    pin.press(forDuration: 0.7)
    app.buttons["libraryPinTapAction"].tap()
    let play = app.buttons["Play"].firstMatch
    XCTAssertTrue(play.waitForExistence(timeout: 5)); play.tap()
    let actionUpdated = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "Play"), object: pin)
    XCTAssertEqual(XCTWaiter.wait(for: [actionUpdated], timeout: 5), .completed)
    pin.tap()
    XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "miniPlayer").firstMatch.waitForExistence(timeout: 5))
    XCTAssertFalse(app.buttons["release-options"].exists)
    pin.press(forDuration: 0.7)
    let menu = XCTAttachment(screenshot: app.screenshot())
    menu.name = "Pinned album native menu and tap action"
    menu.lifetime = .keepAlways; add(menu)
    XCTAssertTrue(pinControl.waitForExistence(timeout: 5)); pinControl.tap()
    XCTAssertTrue(pin.waitForNonExistence(timeout: 5))
    XCTAssertTrue(album.exists)
  }

  @MainActor
  func testEffectsShortcutCanBeHiddenAcrossPlayerPanelsAndRestoredFromSettings() {
    let app = XCUIApplication()
    app.launchArguments = ["--ui-test-music-library", "--ui-test-player", "--ui-test-paused",
      "--ui-test-static-artwork", "--ui-test-light", "-AppleLanguages", "(en)"]
    app.launch()
    XCTAssertTrue(app.buttons["Close player"].waitForExistence(timeout: 20))
    func configure(_ enabled: Bool) {
      app.buttons["Close player"].tap()
      let settings = app.descendants(matching: .any).matching(identifier: "accountSettings").firstMatch
      XCTAssertTrue(settings.waitForExistence(timeout: 5))
      settings.tap()
      let effects = app.buttons["settings-audioEffects"]
      XCTAssertTrue(effects.waitForExistence(timeout: 5))
      effects.tap()
      XCTAssertTrue(app.navigationBars["Audio effects"].waitForExistence(timeout: 5))
      let shortcut = app.switches["settings-effectsShortcut"]
      XCTAssertTrue(shortcut.waitForExistence(timeout: 5))
      if (shortcut.value as? String == "1") != enabled { shortcut.tap() }
      XCTAssertEqual(shortcut.value as? String, enabled ? "1" : "0")
      XCTAssertTrue(app.sliders["settings-speed"].exists)
      XCTAssertTrue(app.sliders["settings-pitch"].exists)
      let shot = XCTAttachment(screenshot: app.screenshot())
      shot.name = "Dedicated audio settings, shortcut \(enabled ? "shown" : "hidden")"
      shot.lifetime = .keepAlways; add(shot)
      app.navigationBars.buttons.firstMatch.tap()
      app.buttons["Done"].tap()
      let mini = app.descendants(matching: .any).matching(identifier: "miniPlayer").firstMatch
      XCTAssertTrue(mini.waitForExistence(timeout: 5)); mini.tap()
      XCTAssertTrue(app.buttons["Close player"].waitForExistence(timeout: 5))
    }
    configure(false)
    app.buttons["playerLyrics"].tap()
    XCTAssertTrue(app.buttons["playerLyricsSources"].waitForExistence(timeout: 8))
    XCTAssertFalse(app.buttons["playerLyricsAudio"].exists)
    app.buttons["playerQueue"].tap()
    XCTAssertTrue(app.buttons["queue-shuffle"].waitForExistence(timeout: 5))
    XCTAssertFalse(app.buttons["Audio"].exists)
    app.buttons["playerMore"].tap()
    XCTAssertTrue(app.buttons["chooseLyricsProvider"].waitForExistence(timeout: 5))
    XCTAssertFalse(app.buttons["Audio"].exists)
    app.buttons["chooseLyricsProvider"].tap()
    let provider = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "lyricsProvider-")).firstMatch
    XCTAssertTrue(provider.waitForExistence(timeout: 5))
    app.buttons["lyricsProviderClose"].tap()
    XCTAssertTrue(provider.waitForNonExistence(timeout: 5))
    configure(true)
    app.buttons["playerLyrics"].tap()
    XCTAssertTrue(app.buttons["playerLyricsAudio"].waitForExistence(timeout: 8))
    app.buttons["playerLyricsAudio"].tap()
    XCTAssertTrue(app.navigationBars["Audio"].waitForExistence(timeout: 5))
    XCTAssertTrue(app.sliders["audioPitch"].exists)
  }

  @MainActor
  func testPlayerAndLyricsFillTheCompactDisplayThroughBothBottomCorners() {
    let app = XCUIApplication()
    app.launchArguments = ["--ui-test-music-library", "--ui-test-player", "--ui-test-paused", "--ui-test-static-artwork", "--ui-test-light", "-AppleLanguages", "(en)"]
    app.launch()
    XCTAssertTrue(app.buttons["Close player"].waitForExistence(timeout: 15))
    func capture(_ name: String) {
      let screenshot = app.screenshot()
      if let image = screenshot.image.cgImage, let data = image.dataProvider?.data,
        let bytes = CFDataGetBytePtr(data) {
        let components = image.bitsPerPixel / 8
        let scale = CGFloat(image.width) / app.frame.width
        let edge = max(1, Int(4 * scale))
        let interior = max(edge + 1, Int(25 * scale))
        for right in [false, true] {
          func index(_ inset: Int) -> Int {
            let x = right ? image.width - inset - 1 : inset
            return (image.height - inset - 1) * image.bytesPerRow + x * components
          }
          let a = index(edge), b = index(interior)
          let difference = (0..<components).map { abs(Int(bytes[a + $0]) - Int(bytes[b + $0])) }.max() ?? 0
          XCTAssertLessThan(difference, 40, "\(name): the bottom \(right ? "right" : "left") corner must continue the player background")
        }
      } else { XCTFail("The player capture must expose its image pixels") }
      let shot = XCTAttachment(screenshot: screenshot)
      shot.name = name
      shot.lifetime = .keepAlways
      add(shot)
    }
    capture("Compact display expanded player")
    app.buttons["Lyrics"].tap()
    XCTAssertTrue(app.buttons["playerLyricsSources"].waitForExistence(timeout: 8))
    capture("Compact display expanded lyrics")
    app.buttons["Close player"].tap()
    XCTAssertTrue(app.otherElements["miniPlayer"].waitForExistence(timeout: 5))
    app.otherElements["miniPlayer"].tap()
    XCTAssertTrue(app.buttons["playerLyricsSources"].waitForExistence(timeout: 5))
    capture("Compact display reopened lyrics")
  }

  @MainActor
  func testLightModeLibraryPlaylistAndDownloadsKeepNativeSurfaces() {
    let app = XCUIApplication()
    app.launchArguments = ["--ui-test-music-library", "--ui-test-light", "--ui-test-player", "--ui-test-paused", "--ui-test-static-artwork", "-AppleLanguages", "(en)"]
    app.launch()
    XCTAssertTrue(app.buttons["Close player"].waitForExistence(timeout: 15))
    app.buttons["Close player"].tap()
    XCTAssertTrue(app.buttons["Playlists"].waitForExistence(timeout: 10))
    for name in ["Library", "Playlists", "Playlist detail"] {
      let capture = XCTAttachment(screenshot: app.screenshot())
      capture.name = "Light mode " + name
      capture.lifetime = .keepAlways
      add(capture)
      if name == "Library" { app.buttons["Playlists"].tap() }
      if name == "Playlists" {
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "libraryPlaylist-local:")).firstMatch.tap()
        XCTAssertTrue(app.buttons["release-options"].waitForExistence(timeout: 5))
      }
    }
    let mini = app.descendants(matching: .any).matching(identifier: "miniPlayer").firstMatch
    XCTAssertTrue(NSPredicate(format: "value == %@", "Dark chrome").evaluate(with: mini))
    app.buttons["release-options"].tap()
    XCTAssertTrue(app.buttons["Add to playlist"].waitForExistence(timeout: 5))
    let menuCapture = XCTAttachment(screenshot: app.screenshot())
    menuCapture.name = "Light mode immersive playlist menu"
    menuCapture.lifetime = .keepAlways
    add(menuCapture)
    app.buttons["Add to playlist"].tap()
    XCTAssertTrue(app.navigationBars["Add to Playlist"].waitForExistence(timeout: 5))
    app.buttons["Reference Playlist"].tap()
    XCTAssertTrue(app.navigationBars["Add to Playlist"].waitForNonExistence(timeout: 5))
    XCTAssertTrue(app.buttons["release-options"].waitForExistence(timeout: 5))
    app.navigationBars.buttons.element(boundBy: 0).tap()
    XCTAssertTrue(app.navigationBars["Playlists"].waitForExistence(timeout: 5))
    XCTAssertTrue(NSPredicate(format: "value == %@", "Light chrome").evaluate(with: mini))
  }

  @MainActor
  func testNativeDownloadsKeepOfflineCollectionsTransfersAndTargetedRemoval() {
    let app = XCUIApplication()
    app.launchArguments = ["--ui-test-download-library", "-AppleLanguages", "(en)"]
    app.launch()
    app.buttons["Downloads"].tap()
    for folder in ["Playlists", "Artists", "Albums", "Songs"] {
      XCTAssertTrue(app.buttons["downloadFolder-" + folder].waitForExistence(timeout: 5))
    }
    XCTAssertFalse(app.buttons["Import"].exists)
    let root = XCTAttachment(screenshot: app.screenshot())
    root.name = "Native downloads category folders"
    root.lifetime = .keepAlways
    add(root)
    app.buttons["downloadFolder-Playlists"].tap()
    app.buttons["downloadCollection-VL-audit-offline-mix"].tap()
    XCTAssertTrue(app.buttons["downloadTrack-local-audit-two"].waitForExistence(timeout: 5))
    XCTAssertTrue(app.buttons["downloadTrack-local-audit-other"].exists)
    XCTAssertFalse(app.buttons["downloadTrack-local-audit-one"].exists)
    XCTAssertTrue(app.buttons["release-options"].exists)
    app.buttons["release-options"].tap()
    app.buttons["Transfers"].tap()
    XCTAssertTrue(app.staticTexts["Transfer fixture unavailable"].waitForExistence(timeout: 5))
    XCTAssertTrue(app.buttons["Retry"].exists)
    app.buttons["Done"].tap()
    app.buttons["collectionDownload-VL-audit-offline-mix"].tap()
    XCTAssertTrue(app.buttons["Only Remove Download"].waitForExistence(timeout: 5))
    app.buttons["Cancel"].tap()
    XCTAssertTrue(app.buttons["downloadTrack-local-audit-two"].exists)
    app.navigationBars.buttons.element(boundBy: 0).tap()
    app.navigationBars.buttons.element(boundBy: 0).tap()
    app.buttons["downloadFolder-Songs"].tap()
    XCTAssertTrue(app.buttons["downloadTrack-local-audit-one"].waitForExistence(timeout: 5))
    app.buttons["Download options"].tap()
    app.buttons["Select"].tap()
    app.buttons["downloadTrack-local-audit-two"].tap()
    app.buttons["downloadTrack-local-audit-other"].tap()
    XCTAssertTrue(app.staticTexts["2 selected"].exists)
    app.buttons["downloadDeleteSelected"].tap()
    let confirmation = app.sheets["Delete download?"]
    XCTAssertTrue(confirmation.waitForExistence(timeout: 5))
    app.buttons["Delete download"].tap()
    XCTAssertTrue(app.buttons["downloadTrack-local-audit-two"].waitForNonExistence(timeout: 5))
    XCTAssertTrue(app.buttons["downloadTrack-local-audit-one"].exists)
    XCTAssertFalse(app.buttons["downloadTrack-local-audit-other"].exists)
    app.navigationBars.buttons.element(boundBy: 0).tap()
    app.buttons["downloadFolder-Playlists"].tap()
    XCTAssertFalse(app.buttons["downloadCollection-VL-audit-offline-mix"].exists)
    XCTAssertTrue(app.staticTexts["Download music to listen offline"].waitForExistence(timeout: 5))
  }

  @MainActor
  func testLibraryLocalPlaylistHoldSupportsPinEditAndConfirmedDeletionWithoutRemovingItsSongs() {
    let app = XCUIApplication()
    app.launchArguments = ["--ui-test-music-library", "-AppleLanguages", "(en)"]
    app.launch()
    app.buttons["Playlists"].tap()
    app.buttons["library-playlists-sort"].tap()
    app.buttons["Grid"].tap()
    let row = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "libraryPlaylist-local:")).firstMatch
    XCTAssertTrue(row.waitForExistence(timeout: 5))
    row.press(forDuration: 0.7)
    XCTAssertTrue(app.buttons["Pin Playlist"].waitForExistence(timeout: 5))
    XCTAssertTrue(app.buttons["Play"].exists)
    XCTAssertTrue(app.buttons["Shuffle"].exists)
    XCTAssertTrue(app.buttons["Download"].exists)
    app.buttons["Pin Playlist"].tap()
    row.press(forDuration: 0.7)
    XCTAssertTrue(app.buttons["Unpin Playlist"].waitForExistence(timeout: 5))
    app.buttons["Unpin Playlist"].tap()
    XCTAssertFalse(app.alerts["Pin limit reached"].exists)
    row.press(forDuration: 0.7)
    app.buttons["Edit Playlist"].tap()
    let name = app.textFields["newLibraryPlaylistName"]
    XCTAssertTrue(name.waitForExistence(timeout: 5))
    name.tap()
    name.coordinate(withNormalizedOffset: CGVector(dx: 0.98, dy: 0.5)).tap()
    name.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: "Reference Playlist".count))
    name.typeText("Edited library playlist")
    XCTAssertEqual(name.value as? String, "Edited library playlist")
    app.buttons["playlist-editor-save"].tap()
    XCTAssertTrue(name.waitForNonExistence(timeout: 5))
    XCTAssertTrue(app.staticTexts["Edited library playlist"].waitForExistence(timeout: 5))
    row.press(forDuration: 0.7)
    let menu = XCTAttachment(screenshot: app.screenshot())
    menu.name = "Native library playlist context menu"
    menu.lifetime = .keepAlways
    add(menu)
    app.buttons["Delete playlist"].tap()
    let confirmation = app.alerts["Delete playlist?"]
    XCTAssertTrue(confirmation.waitForExistence(timeout: 5))
    confirmation.buttons["Cancel"].tap()
    XCTAssertTrue(row.waitForExistence(timeout: 5))
    row.press(forDuration: 0.7)
    app.buttons["Delete playlist"].tap()
    XCTAssertTrue(confirmation.waitForExistence(timeout: 5))
    let dialog = XCTAttachment(screenshot: app.screenshot())
    dialog.name = "Native local playlist deletion confirmation"
    dialog.lifetime = .keepAlways
    add(dialog)
    confirmation.buttons["Delete playlist"].tap()
    XCTAssertTrue(row.waitForNonExistence(timeout: 5))
    app.navigationBars.buttons.element(boundBy: 0).tap()
    XCTAssertTrue(app.buttons["libraryAlbum-browse:library-release-0"].waitForExistence(timeout: 5))
    app.buttons["Songs"].tap()
    XCTAssertTrue(app.buttons["libraryTrack-library-audit-0-0"].waitForExistence(timeout: 5))
  }

  @MainActor
  func testLibraryAlbumMenusShareActionsAndRequireConfirmationBeforeRemovingOnlyThatAlbum() {
    let app = XCUIApplication()
    app.launchArguments = ["--ui-test-music-library", "-AppleLanguages", "(en)"]
    app.launch()
    let recent = app.buttons["libraryAlbum-browse:library-release-3"]
    XCTAssertTrue(recent.waitForExistence(timeout: 10))
    recent.press(forDuration: 0.7)
    XCTAssertTrue(app.buttons["Add to playlist"].waitForExistence(timeout: 5))
    XCTAssertTrue(app.buttons["Download"].exists)
    XCTAssertTrue(app.buttons["Favorite"].exists)
    XCTAssertTrue(app.buttons["Share"].exists)
    XCTAssertTrue(app.buttons["Play"].exists)
    XCTAssertTrue(app.buttons["Shuffle"].exists)
    XCTAssertFalse(app.buttons["Add to Library"].exists)
    XCTAssertFalse(app.otherElements["collectionOptionsDrawer"].exists)
    let recentMenu = XCTAttachment(screenshot: app.screenshot())
    recentMenu.name = "Recent album native actions"
    recentMenu.lifetime = .keepAlways
    add(recentMenu)
    app.buttons["Add to playlist"].tap()
    XCTAssertTrue(app.navigationBars["Add to Playlist"].waitForExistence(timeout: 5))
    app.buttons["Reference Playlist"].tap()
    XCTAssertTrue(app.navigationBars["Add to Playlist"].waitForNonExistence(timeout: 5))
    XCTAssertTrue(recent.exists)
    recent.press(forDuration: 0.7)
    app.buttons["Favorite"].tap()
    recent.press(forDuration: 0.7)
    XCTAssertTrue(app.buttons["Undo Favorite"].waitForExistence(timeout: 5))
    app.buttons["Remove from Library"].tap()
    XCTAssertTrue(app.sheets["Remove from Library?"].waitForExistence(timeout: 5))
    if app.buttons["Cancel"].exists { app.buttons["Cancel"].tap() }
    else {
      app.otherElements["PopoverDismissRegion"]
        .coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.75)).tap()
    }
    XCTAssertTrue(recent.waitForExistence(timeout: 5))
    app.buttons["Albums"].tap()
    XCTAssertTrue(app.navigationBars["Albums"].waitForExistence(timeout: 5))
    let album = app.buttons["libraryAlbums-browse:library-release-3"]
    if !album.isHittable { app.swipeUp() }
    XCTAssertTrue(album.waitForExistence(timeout: 5))
    album.press(forDuration: 0.7)
    XCTAssertTrue(app.buttons["Undo Favorite"].waitForExistence(timeout: 5))
    XCTAssertTrue(app.buttons["Add to playlist"].exists)
    app.buttons["Remove from Library"].tap()
    let confirmation = XCTAttachment(screenshot: app.screenshot())
    confirmation.name = "Native album removal confirmation from library grid"
    confirmation.lifetime = .keepAlways
    add(confirmation)
    app.buttons["Remove from Library"].tap()
    XCTAssertTrue(album.waitForNonExistence(timeout: 5))
    app.navigationBars.buttons.element(boundBy: 0).tap()
    XCTAssertTrue(recent.waitForNonExistence(timeout: 5))
    XCTAssertTrue(app.buttons["libraryAlbum-browse:library-release-2"].exists)
    app.buttons["Playlists"].tap()
    app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "libraryPlaylist-local:")).firstMatch.tap()
    XCTAssertTrue(app.buttons["songOptions-library-audit-3-0"].waitForExistence(timeout: 5))
    XCTAssertTrue(app.buttons["songOptions-library-audit-3-1"].exists)
    XCTAssertTrue(app.buttons["songOptions-library-audit-3-2"].exists)
    XCTAssertTrue(app.buttons["songOptions-library-audit-0-0"].exists)
  }

  @MainActor
  func testOwnedPlaylistManagementRenamesAndRequiresDeleteConfirmation() {
    let app = XCUIApplication()
    app.launchArguments = ["--ui-test-account-management"]
    app.launch()
    let card = app.buttons["browseCard-VLreference"]
    XCTAssertTrue(card.waitForExistence(timeout: 10))
    card.press(forDuration: 0.7)
    XCTAssertTrue(app.buttons["Rename"].waitForExistence(timeout: 5))
    app.buttons["Rename"].tap()
    let name = app.textFields["Playlist name"]
    XCTAssertTrue(name.waitForExistence(timeout: 5))
    name.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: "Reference account playlist".count))
    name.typeText("Renamed account playlist")
    app.buttons["Save name"].tap()
    XCTAssertTrue(name.waitForNonExistence(timeout: 5))
    XCTAssertTrue(app.staticTexts["Renamed account playlist"].waitForExistence(timeout: 5))
    card.press(forDuration: 0.7)
    app.buttons["Delete playlist"].tap()
    XCTAssertTrue(app.staticTexts["Delete playlist?"].waitForExistence(timeout: 5))
    let confirmation = app.alerts["Delete playlist?"]
    XCTAssertTrue(confirmation.waitForExistence(timeout: 5))
    let capture = XCTAttachment(screenshot: app.screenshot())
    capture.name = "native-delete-playlist-confirmation"
    capture.lifetime = .keepAlways
    add(capture)
    confirmation.buttons["Cancel"].tap()
    XCTAssertTrue(confirmation.waitForNonExistence(timeout: 5))
    XCTAssertTrue(card.waitForExistence(timeout: 5))
    card.press(forDuration: 0.7)
    app.buttons["Delete playlist"].tap()
    let confirm = app.alerts["Delete playlist?"].buttons["Delete playlist"]
    XCTAssertTrue(confirm.waitForExistence(timeout: 5))
    confirm.tap()
    XCTAssertTrue(card.waitForNonExistence(timeout: 5))
  }
  @MainActor
  func testAccountPlaylistFormKeepsServerErrorsAndCreatesRemotely() {
    let app = XCUIApplication()
    app.launchArguments = ["--ui-test-account-playlists"]
    app.launch()
    let track = app.buttons["songCard-account-fixture-song"]
    XCTAssertTrue(track.waitForExistence(timeout: 10))
    track.press(forDuration: 0.7)
    app.buttons["Add to playlist"].tap()
    XCTAssertTrue(app.buttons["accountPlaylist-readonly"].waitForExistence(timeout: 5))
    app.buttons["accountPlaylist-readonly"].tap()
    XCTAssertTrue(app.alerts["Couldn’t update playlist"].waitForExistence(timeout: 5))
    app.alerts.buttons["OK"].tap()
    XCTAssertTrue(app.navigationBars["Add to Playlist"].exists)
    app.buttons["accountPlaylist-reference"].tap()
    XCTAssertTrue(app.navigationBars["Add to Playlist"].waitForNonExistence(timeout: 5))
    track.press(forDuration: 0.7)
    app.buttons["Add to playlist"].tap()
    let name = app.textFields["Playlist name"]
    XCTAssertTrue(name.waitForExistence(timeout: 5))
    name.tap()
    name.typeText("Created remotely")
    app.buttons["Create and Add"].tap()
    XCTAssertTrue(app.navigationBars["Add to Playlist"].waitForNonExistence(timeout: 5))
    track.press(forDuration: 0.7)
    app.buttons["Add to playlist"].tap()
    XCTAssertTrue(app.buttons["accountPlaylist-created-reference"].waitForExistence(timeout: 5))
  }
  @MainActor
  func testOnDeviceShelfShowsAllAndOpensOnlyTheSavedOfflineCollection() {
    let app = XCUIApplication()
    app.launchArguments = ["--ui-test-download-library", "--ui-test-offline-shelf", "-AppleLanguages", "(en)"]
    app.launch()
    app.buttons["Downloads"].tap()
    app.buttons["downloadFolder-Playlists"].tap()
    app.swipeUp()
    let last = app.buttons["downloadCollection-stored-5"]
    XCTAssertTrue(last.waitForExistence(timeout: 5))
    last.tap()
    XCTAssertTrue(app.buttons["downloadTrack-local-audit-two"].waitForExistence(timeout: 5))
    XCTAssertTrue(app.buttons["downloadTrack-local-audit-other"].exists)
    XCTAssertFalse(app.buttons["downloadTrack-local-audit-one"].exists)
    app.navigationBars.buttons.element(boundBy: 0).tap()
    XCTAssertTrue(app.navigationBars["Playlists"].waitForExistence(timeout: 5))
  }
  @MainActor
  func testNativePlaylistPinCanBeToggledWithoutOpeningOrPlayingThePlaylist() {
    let app = XCUIApplication()
    app.launchArguments = ["--ui-test-pin-playlist", "-AppleLanguages", "(en)"]
    app.launch()
    let playlist = app.buttons["browseCard-VLaudit-playlist"]
    XCTAssertTrue(playlist.waitForExistence(timeout: 10))
    playlist.press(forDuration: 0.7)
    XCTAssertTrue(app.buttons["Pin Playlist"].waitForExistence(timeout: 5))
    app.buttons["Pin Playlist"].tap()
    XCTAssertTrue(app.buttons["Pin Playlist"].waitForNonExistence(timeout: 5))
    XCTAssertTrue(playlist.exists)
    XCTAssertFalse(app.buttons["miniNext"].exists)
    playlist.press(forDuration: 0.7)
    XCTAssertTrue(app.buttons["Unpin Playlist"].waitForExistence(timeout: 5))
    let capture = XCTAttachment(screenshot: app.screenshot())
    capture.name = "Native playlist menu with saved pin state"
    capture.lifetime = .keepAlways
    add(capture)
    app.buttons["Unpin Playlist"].tap()
    XCTAssertTrue(app.buttons["Unpin Playlist"].waitForNonExistence(timeout: 5))
    playlist.press(forDuration: 0.7)
    XCTAssertTrue(app.buttons["Pin Playlist"].waitForExistence(timeout: 5))
  }
  @MainActor
  func testExploreCategorySurvivesCancelledBackAndReturnsToGrid() {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = ["--ui-test-explore", "-AppleLanguages", "(en)"]
    app.launch()
    let browse = app.buttons["browseCategories"]
    for _ in 0..<18 {
      if browse.waitForExistence(timeout: 1), browse.isHittable { break }
      app.swipeUp(velocity: .fast)
    }
    guard browse.exists && browse.isHittable else { XCTFail("Browse Categories unavailable"); return }
    browse.coordinate(withNormalizedOffset: CGVector(dx: 0.96, dy: 0.5)).tap()
    let categories = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "exploreCategory-"))
    guard categories.firstMatch.waitForExistence(timeout: 30) else {
      XCTFail("Explore grid unavailable")
      return
    }
    for index in 0...1 {
      let category = categories.element(boundBy: index)
      let title = category.label
      category.tap()
      let bar = app.navigationBars[title]
      XCTAssertTrue(bar.waitForExistence(timeout: 10))
      let cards = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "browseCard-"))
      guard cards.firstMatch.waitForExistence(timeout: 30) else {
        XCTFail("Missing catalogue cards for " + title)
        return
      }
      let card = app.buttons[cards.firstMatch.identifier].firstMatch
      let origin = bar.coordinate(withNormalizedOffset: .zero)
      let offset = card.frame.minY - bar.frame.minY - 8
      let edge = origin.withOffset(CGVector(dx: 2, dy: offset))
      let partial = origin.withOffset(CGVector(dx: bar.frame.width * 0.16, dy: offset))
      edge.press(forDuration: 0.1, thenDragTo: partial, withVelocity: .slow, thenHoldForDuration: 0.4)
      XCTAssertTrue(bar.exists)
      XCTAssertTrue(card.isHittable)
      if index == 0 {
        let end = origin.withOffset(CGVector(dx: bar.frame.width * 0.9, dy: offset))
        edge.press(forDuration: 0.1, thenDragTo: end, withVelocity: .fast, thenHoldForDuration: 0)
      } else {
        bar.buttons.firstMatch.tap()
      }
      XCTAssertTrue(bar.waitForNonExistence(timeout: 5))
      XCTAssertTrue(category.waitForExistence(timeout: 5))
      XCTAssertTrue(category.isHittable)
    }
  }

  @MainActor
  func testSearchCategoryCardPushesCatalogueAndReturnsToCategory() {
    let app = XCUIApplication()
    app.launchArguments = ["--ui-test-search-categories", "-AppleLanguages", "(en)"]
    app.launch()
    let categories = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "searchCategory-"))
    let category = categories.firstMatch
    guard category.waitForExistence(timeout: 30) else {
      XCTFail("Search categories did not load: " + app.debugDescription)
      return
    }
    let categoryTitle = category.label
    category.tap()
    let categoryBar = app.navigationBars[categoryTitle]
    XCTAssertTrue(categoryBar.waitForExistence(timeout: 10))
    let card = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "browseCard-")).firstMatch
    guard card.waitForExistence(timeout: 30) else { XCTFail("Category catalogue cards did not load"); return }
    XCTAssertTrue(card.isHittable)
    card.tap()
    XCTAssertTrue(categoryBar.waitForNonExistence(timeout: 10))
    let back = app.buttons["BackButton"].firstMatch
    guard back.waitForExistence(timeout: 5) else { XCTFail("Catalogue destination has no back button"); return }
    let unwantedReturn = expectation(for: NSPredicate(format: "exists == true"), evaluatedWith: categoryBar)
    unwantedReturn.isInverted = true
    wait(for: [unwantedReturn], timeout: 1.5)
    back.tap()
    XCTAssertTrue(categoryBar.waitForExistence(timeout: 10))
    XCTAssertTrue(card.waitForExistence(timeout: 5))
  }

  @MainActor
  func testNativeSearchAlbumMenuOpensTheSelectedRelease() {
    let app = XCUIApplication()
    app.launchArguments = ["--ui-test-search-browse-menu", "-AppleLanguages", "(en)"]
    app.launch()
    let release = app.buttons["browseResult-MPREb_YWjvGjCFaW6"]
    XCTAssertTrue(release.waitForExistence(timeout: 10))
    release.press(forDuration: 0.7)
    XCTAssertTrue(app.buttons["Download all"].waitForExistence(timeout: 5))
    XCTAssertFalse(app.otherElements["collectionOptionsDrawer"].exists)
    XCTAssertFalse(app.buttons["Open artist The Weeknd"].exists)
    app.buttons["Open album"].tap()
    let opened = app.buttons["The Weeknd"].firstMatch.waitForExistence(timeout: 20)
    let screenshot = XCTAttachment(screenshot: app.screenshot())
    screenshot.name = "Search menu opens the selected release"
    screenshot.lifetime = .keepAlways; add(screenshot)
    guard opened else {
      XCTFail("Selected album missing after the menu action: " + app.debugDescription)
      return
    }
    XCTAssertTrue(app.buttons["release-options"].exists)
    XCTAssertTrue(app.staticTexts["Hurry Up Tomorrow"].firstMatch.exists)
    app.buttons["BackButton"].tap()
    XCTAssertTrue(release.waitForExistence(timeout: 5))
    XCTAssertEqual(app.searchFields["Artists, songs, lyrics and more"].value as? String, "Hurry Up Tomorrow")
  }
  @MainActor
  func testNativeMainSearchKeepsLocalResultsAndDismissesKeyboardOnSelection() {
    let app = XCUIApplication()
    app.launchArguments = ["--ui-test-local-library", "-AppleLanguages", "(en)"]
    app.launch()
    app.tabBars.firstMatch.buttons["Search"].tap()
    let search = app.searchFields["Artists, songs, lyrics and more"]
    XCTAssertTrue(search.waitForExistence(timeout: 5))
    XCTAssertTrue(search.isHittable)
    XCTAssertGreaterThan(search.frame.width, 300)
    XCTAssertFalse(app.keyboards.firstMatch.exists)
    let idle = XCTAttachment(screenshot: app.screenshot())
    idle.name = "Search native field before focus"
    idle.lifetime = .keepAlways
    add(idle)
    search.tap()
    XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
    app.segmentedControls["searchScope"].buttons["Library"].tap()
    search.tap()
    search.typeText("First")
    let result = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "First local track,")).firstMatch
    XCTAssertTrue(result.waitForExistence(timeout: 5))
    XCTAssertFalse(app.buttons["songOptions-local-audit-other"].exists)
    let capture = XCTAttachment(screenshot: app.screenshot())
    capture.name = "Native main search with local results"
    capture.lifetime = .keepAlways
    add(capture)
    result.tap()
    XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5))
    XCTAssertTrue(app.buttons["miniNext"].waitForExistence(timeout: 5))
    let transport = app.buttons["miniTransportToggle"]
    XCTAssertTrue(transport.waitForExistence(timeout: 5))
    if transport.label == "Pause" { transport.tap() }
    XCTAssertEqual(result.value as? String, "Paused")
    let paused = XCTAttachment(screenshot: app.screenshot())
    paused.name = "Selected search result keeps its waveform in pause"
    paused.lifetime = .keepAlways
    add(paused)
    XCTAssertEqual(search.value as? String, "First")
    app.tabBars.firstMatch.buttons["Library"].tap()
    app.buttons["Songs"].firstMatch.tap()
    let savedRow = app.buttons["libraryTrack-local-audit-one"]
    let otherRow = app.buttons["libraryTrack-local-audit-other"]
    XCTAssertTrue(savedRow.waitForExistence(timeout: 5))
    XCTAssertEqual(savedRow.value as? String, "Paused")
    XCTAssertEqual(otherRow.value as? String, "")
    let libraryPause = XCTAttachment(screenshot: app.screenshot())
    libraryPause.name = "Native saved songs keep the same paused recording indicator"
    libraryPause.lifetime = .keepAlways; add(libraryPause)
    otherRow.tap()
    XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(
      predicate: NSPredicate(format: "value == 'Paused'"), object: otherRow)], timeout: 5), .completed)
    XCTAssertEqual(savedRow.value as? String, "")
    app.tabBars.firstMatch.buttons["Search"].tap()
    XCTAssertEqual(search.value as? String, "First")
    XCTAssertEqual(result.value as? String, "")
    search.tap()
    search.buttons["Clear text"].tap()
    XCTAssertTrue(app.staticTexts["Recent searches"].waitForExistence(timeout: 5))
    XCTAssertTrue(app.segmentedControls["searchScope"].buttons["Library"].isSelected)
  }

  @MainActor
  func testMusicHapticsTogglesDirectlyWithoutPresentingAMenu() {
    let app = XCUIApplication()
    app.launchArguments = ["--ui-test-player", "--ui-test-music-library", "--ui-test-paused",
      "--ui-test-haptics-supported", "-AppleLanguages", "(en)"]
    app.launch()
    let haptics = app.buttons["playerMusicHaptics"]
    XCTAssertTrue(haptics.waitForExistence(timeout: 10))
    XCTAssertEqual(haptics.value as? String, "Paused")
    let position = app.descendants(matching: .any).matching(identifier: "Playback position").firstMatch
    XCTAssertTrue(position.exists)
    XCTAssertEqual(haptics.frame.midX, position.frame.midX, accuracy: 2)
    haptics.tap()
    XCTAssertEqual(haptics.value as? String, "On")
    XCTAssertFalse(app.buttons["Music Haptics settings"].exists)
    XCTAssertEqual(app.buttons.matching(identifier: "playerMore").count, 1)
    haptics.tap()
    XCTAssertEqual(haptics.value as? String, "Paused")
    app.buttons["Close player"].tap()
    app.buttons["Settings"].tap()
    let row = app.buttons["settings-musicHaptics"]
    XCTAssertTrue(row.waitForExistence(timeout: 5))
    if !row.isHittable { app.swipeUp() }
    row.tap()
    let toggle = app.switches["musicHapticsEnabled"]
    XCTAssertTrue(toggle.waitForExistence(timeout: 5))
    XCTAssertTrue(toggle.isEnabled)
    XCTAssertEqual(toggle.value as? String, "0")
  }
  @MainActor
  func testSubmittingSearchWaitsForTheResponseAndKeepsFiltersDuringRefinement() {
    let app = XCUIApplication()
    app.launchArguments = ["--ui-test-search-transition", "-AppleLanguages", "(en)"]
    app.launch()
    app.tabBars.firstMatch.buttons["Search"].tap()
    let field = app.searchFields["Artists, songs, lyrics and more"]
    XCTAssertTrue(field.waitForExistence(timeout: 5))
    field.tap()
    field.typeText("Known recording\n")
    XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5))
    XCTAssertFalse(app.buttons["searchSong-search-transition-track"].exists)
    XCTAssertFalse(app.buttons["searchFilter-All"].exists)
    XCTAssertFalse(app.activityIndicators.firstMatch.exists)
    XCTAssertTrue(app.buttons["searchSong-search-transition-track"].waitForExistence(timeout: 10))
    XCTAssertTrue(app.buttons["searchFilter-All"].exists)
    XCTAssertFalse(app.buttons["searchFilter-Videos"].exists)
    XCTAssertFalse(app.segmentedControls["searchScope"].exists)
    app.buttons["searchFilter-Albums"].tap()
    XCTAssertTrue(app.buttons["searchFilter-All"].exists)
    XCTAssertFalse(app.segmentedControls["searchScope"].exists)
    XCTAssertFalse(app.buttons["searchSong-search-transition-track"].exists)
    XCTAssertTrue(app.buttons["browseResult-reference-release"].waitForExistence(timeout: 10))
    for (query, message) in [("No match", "No Results"), ("Offline", "Search failed")] {
      field.tap()
      field.buttons["Clear text"].tap()
      field.typeText(query + "\n")
      XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", message))
        .firstMatch.waitForExistence(timeout: 10))
      XCTAssertFalse(app.buttons["browseResult-reference-release"].exists)
      XCTAssertFalse(app.keyboards.firstMatch.exists)
    }
    XCTAssertTrue(app.buttons["Retry"].exists)
    XCTAssertFalse(app.buttons["miniNext"].exists)
  }
  @MainActor
  func testPopularArtistsOpenTheirOwnPagesAndReturnToTheSubmittedSearch() {
    let app = XCUIApplication()
    app.launchArguments = ["--ui-test-local-library", "-AppleLanguages", "(en)"]
    app.launch()
    app.tabBars.firstMatch.buttons["Search"].tap()
    let field = app.searchFields["Artists, songs, lyrics and more"]
    for artist in ["The Weeknd", "Michael Jackson", "Daft Punk", "Édith Piaf", "Bad Bunny"] {
      XCTAssertTrue(field.waitForExistence(timeout: 5))
      field.tap()
      let clear = field.buttons["Clear text"]
      if clear.exists { clear.tap() }
      field.typeText(artist + "\n")
      let filter = app.buttons["searchFilter-Artists"]
      XCTAssertTrue(filter.waitForExistence(timeout: 25))
      filter.tap()
      let row = app.buttons.matching(NSPredicate(
        format: "identifier BEGINSWITH %@ AND label BEGINSWITH[cd] %@", "browseResult-", artist)).firstMatch
      XCTAssertTrue(row.waitForExistence(timeout: 25), artist)
      row.tap()
      let heading = app.descendants(matching: .any).matching(identifier: "artist-title").firstMatch
      XCTAssertTrue(heading.waitForExistence(timeout: 25), artist)
      XCTAssertEqual(heading.label.lowercased(), artist.lowercased())
      XCTAssertFalse(app.buttons["miniNext"].exists)
      let capture = XCTAttachment(screenshot: app.screenshot())
      capture.name = "Catalogue artist redesign - " + artist
      capture.lifetime = .keepAlways
      add(capture)
      app.navigationBars.buttons.firstMatch.tap()
      XCTAssertTrue(row.waitForExistence(timeout: 5))
      XCTAssertEqual(field.value as? String, artist)
    }
  }
  @MainActor
  func testReselectingSearchFromArtistReturnsToResultsBeforeFocusingTheField() {
    let app = XCUIApplication()
    app.launchArguments = ["--ui-test-search-transition", "--ui-test-light", "-AppleLanguages", "(en)"]
    app.launch()
    let searchTab = app.tabBars.firstMatch.buttons["Search"]
    searchTab.tap()
    let field = app.searchFields["Artists, songs, lyrics and more"]
    XCTAssertTrue(field.waitForExistence(timeout: 5))
    field.tap(); field.typeText("Known\n")
    let filter = app.buttons["searchFilter-Artists"]
    XCTAssertTrue(filter.waitForExistence(timeout: 10)); filter.tap()
    let artist = app.buttons["browseResult-UC-reference-artist"]
    XCTAssertTrue(artist.waitForExistence(timeout: 10)); artist.tap()
    let favorite = app.buttons["artist-favorite"]
    XCTAssertTrue(favorite.waitForExistence(timeout: 10))
    searchTab.tap()
    XCTAssertTrue(favorite.waitForNonExistence(timeout: 5))
    XCTAssertTrue(field.waitForExistence(timeout: 5))
    XCTAssertEqual(field.value as? String, "Known")
    XCTAssertFalse(app.keyboards.firstMatch.exists, "The first repeat tap returns from the artist; the next one edits the search")
    XCTAssertTrue(artist.exists)
    let shot = XCTAttachment(screenshot: app.screenshot())
    shot.name = "Search tab returns from artist to the same clear results"
    shot.lifetime = .keepAlways; add(shot)
    searchTab.tap()
    XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
    XCTAssertEqual(field.value as? String, "Known")
  }

  @MainActor
  func testReselectingSearchTabFocusesTheNativeFieldWithoutLosingTheQuery() {
    let app = XCUIApplication()
    app.launchArguments = ["--ui-test-search-transition", "-AppleLanguages", "(en)"]
    app.launch()
    let searchTab = app.tabBars.firstMatch.buttons["Search"]
    searchTab.tap()
    let field = app.searchFields["Artists, songs, lyrics and more"]
    XCTAssertTrue(field.waitForExistence(timeout: 5))
    XCTAssertFalse(app.keyboards.firstMatch.exists)
    searchTab.tap()
    XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
    field.typeText("Known\n")
    XCTAssertTrue(app.buttons["searchSong-search-transition-track"].waitForExistence(timeout: 10))
    XCTAssertFalse(app.keyboards.firstMatch.exists)
    searchTab.tap()
    XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
    XCTAssertEqual(field.value as? String, "Known")
  }
  @MainActor
  func testArtistDiscographyLoadsItsCompleteGridAndKeepsTheAlbumBackStack() {
    let app = XCUIApplication()
    app.launchArguments = ["--ui-test-local-library", "-AppleLanguages", "(en)"]
    app.launch()
    app.tabBars.firstMatch.buttons["Search"].tap()
    let field = app.searchFields["Artists, songs, lyrics and more"]
    field.tap(); field.typeText("colby!\n")
    let filter = app.buttons["searchFilter-Artists"]
    XCTAssertTrue(filter.waitForExistence(timeout: 25)); filter.tap()
    let artist = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@ AND label BEGINSWITH %@", "browseResult-", "colby!")).firstMatch
    XCTAssertTrue(artist.waitForExistence(timeout: 25)); artist.tap()
    let allReleases = app.buttons["shelf-all-Singles & EPs"]
    XCTAssertTrue(allReleases.waitForExistence(timeout: 25))
    for _ in 0..<4 where !allReleases.isHittable { app.swipeUp(velocity: .slow) }
    allReleases.tap()
    XCTAssertTrue(app.navigationBars["Singles & EPs"].waitForExistence(timeout: 5))
    let grid = app.scrollViews["catalogue-shelf-grid"]
    XCTAssertTrue(grid.waitForExistence(timeout: 25))
    XCTAssertGreaterThan(Int(grid.value as? String ?? "") ?? 0, 10)
    let capture = XCTAttachment(screenshot: app.screenshot())
    capture.name = "Complete artist Singles and EPs grid"; capture.lifetime = .keepAlways; add(capture)
    let release = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "browseCard-MPRE")).firstMatch
    XCTAssertTrue(release.exists); release.tap()
    XCTAssertTrue(app.buttons["release-options"].waitForExistence(timeout: 25))
    app.navigationBars.buttons.firstMatch.tap()
    XCTAssertTrue(grid.waitForExistence(timeout: 5))
    app.navigationBars.buttons.firstMatch.tap()
    XCTAssertTrue(allReleases.waitForExistence(timeout: 5))
    app.navigationBars.buttons.firstMatch.tap()
    XCTAssertTrue(artist.waitForExistence(timeout: 5))
    XCTAssertEqual(field.value as? String, "colby!")
    XCTAssertFalse(app.buttons["miniNext"].exists)
  }

  @MainActor
  func testArtistFeaturedReleaseAddsTheWholeAlbumAndKeepsItsNavigationSeparate() {
    let app = XCUIApplication()
    app.launchArguments = ["--ui-test-music-library", "-AppleLanguages", "(en)"]
    app.launch()
    app.tabBars.firstMatch.buttons["Search"].tap()
    let field = app.searchFields["Artists, songs, lyrics and more"]
    XCTAssertTrue(field.waitForExistence(timeout: 15))
    field.tap(); field.typeText("colby!\n")
    let filter = app.buttons["searchFilter-Artists"]
    XCTAssertTrue(filter.waitForExistence(timeout: 25)); filter.tap()
    let artist = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@ AND label BEGINSWITH %@", "browseResult-", "colby!")).firstMatch
    XCTAssertTrue(artist.waitForExistence(timeout: 25)); artist.tap()
    let addRelease = app.buttons["artist-featured-add"]
    XCTAssertTrue(addRelease.waitForExistence(timeout: 25))
    if !addRelease.isHittable { app.swipeUp(velocity: .slow) }
    addRelease.tap()
    let saved = app.descendants(matching: .any).matching(identifier: "artist-featured-saved").firstMatch
    XCTAssertTrue(saved.waitForExistence(timeout: 25))
    XCTAssertFalse(addRelease.exists)
    XCTAssertFalse(app.buttons["release-options"].exists,
      "Adding from the card must not also open the release")
    let capture = XCTAttachment(screenshot: app.screenshot())
    capture.name = "Artist featured release saved to the unified library"
    capture.lifetime = .keepAlways; add(capture)
    app.buttons["artist-featured-release"].tap()
    XCTAssertTrue(app.buttons["release-options"].waitForExistence(timeout: 25))
    XCTAssertFalse(app.buttons["release-add-full"].exists,
      "The card's plus must add the complete release")
    app.navigationBars.buttons.firstMatch.tap()
    XCTAssertTrue(saved.waitForExistence(timeout: 5))
  }

  @MainActor
  func testColbyArtistShowsItsLogoAndFavoritesWithoutAddingEveryTrack() {
    let app = XCUIApplication()
    let tablet = UIDevice.current.userInterfaceIdiom == .pad
    if tablet { XCUIDevice.shared.orientation = .landscapeLeft }
    app.launchArguments = [tablet ? "--ui-test-search" : "--ui-test-local-library", "-AppleLanguages", "(en)"]
    app.launch()
    if !tablet { app.tabBars.firstMatch.buttons["Search"].tap() }
    let field = app.searchFields["Artists, songs, lyrics and more"]
    field.tap(); field.typeText("colby!\n")
    let filter = app.buttons["searchFilter-Artists"]
    XCTAssertTrue(filter.waitForExistence(timeout: 25)); filter.tap()
    let row = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@ AND label BEGINSWITH %@", "browseResult-", "colby!")).firstMatch
    XCTAssertTrue(row.waitForExistence(timeout: 25)); row.tap()
    let logo = app.images.matching(identifier: "artist-title").firstMatch
    XCTAssertTrue(logo.waitForExistence(timeout: 35))
    XCTAssertEqual(logo.label, "colby!")
    let capture = XCTAttachment(screenshot: app.screenshot())
    capture.name = "colby artist motion and official logo"; capture.lifetime = .keepAlways; add(capture)
    let favorite = app.buttons["artist-favorite"]
    XCTAssertEqual(favorite.value as? String, "Off")
    favorite.tap()
    XCTAssertEqual(favorite.value as? String, "On")
    app.buttons["artist-all-songs"].tap()
    XCTAssertTrue(app.navigationBars["Top Songs"].waitForExistence(timeout: 5))
    let fullSongs = app.collectionViews["artist-top-songs-list"]
    XCTAssertTrue(fullSongs.waitForExistence(timeout: 25))
    XCTAssertGreaterThan(Int(fullSongs.value as? String ?? "") ?? 0, 5)
    let fullCapture = XCTAttachment(screenshot: app.screenshot())
    fullCapture.name = "colby full top songs, beyond the artist preview"; fullCapture.lifetime = .keepAlways; add(fullCapture)
    let songOptions = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Options for ")).firstMatch
    songOptions.tap()
    app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "View Album")).firstMatch.tap()
    XCTAssertTrue(app.buttons["release-options"].waitForExistence(timeout: 20))
    app.navigationBars.buttons.firstMatch.tap()
    XCTAssertTrue(fullSongs.waitForExistence(timeout: 5))
    app.navigationBars.buttons.firstMatch.tap()
    XCTAssertTrue(favorite.waitForExistence(timeout: 5))
    app.tabBars.firstMatch.buttons["Library"].tap()
    app.buttons["Artists"].tap()
    let saved = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@ AND label CONTAINS %@", "libraryArtist-", "colby!")).firstMatch
    XCTAssertTrue(saved.waitForExistence(timeout: 5))
    saved.tap()
    XCTAssertTrue(app.buttons["artist-favorite"].waitForExistence(timeout: 20))
    let options = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Options for ")).firstMatch
    XCTAssertTrue(options.waitForExistence(timeout: 5)); options.tap()
    app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "View Album")).firstMatch.tap()
    XCTAssertTrue(app.buttons["release-options"].waitForExistence(timeout: 20))
    app.navigationBars.buttons.firstMatch.tap()
    XCTAssertTrue(app.buttons["artist-favorite"].waitForExistence(timeout: 5))
    app.navigationBars.buttons.firstMatch.tap()
    XCTAssertTrue(saved.waitForExistence(timeout: 5))
    app.navigationBars.buttons.firstMatch.tap()
    XCTAssertTrue(app.buttons["Artists"].waitForExistence(timeout: 5))
    XCTAssertFalse(app.buttons["miniNext"].exists)
  }

  @MainActor
  func testSongMenusPushCataloguePagesAndPlayerDoesNotReturnOnBack() {
    let app = XCUIApplication()
    app.launchArguments = ["--ui-test-local-library", "-AppleLanguages", "(en)"]
    app.launch()
    app.tabBars.firstMatch.buttons["Search"].tap()
    let field = app.searchFields["Artists, songs, lyrics and more"]
    field.tap(); field.typeText("Blinding Lights The Weeknd\n")
    let songs = app.buttons["searchFilter-Songs"]
    XCTAssertTrue(songs.waitForExistence(timeout: 25)); songs.tap()
    let song = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@ AND label CONTAINS[cd] %@ AND label CONTAINS[cd] %@", "searchSong-", "Blinding Lights", "Weeknd")).firstMatch
    XCTAssertTrue(song.waitForExistence(timeout: 25))
    let options = app.buttons["songOptions-" + song.identifier.replacingOccurrences(of: "searchSong-", with: "")]
    options.tap()
    app.buttons["View Artist"].tap()
    XCTAssertTrue(app.buttons["artist-favorite"].waitForExistence(timeout: 20))
    XCTAssertFalse(app.buttons["miniNext"].exists)
    app.navigationBars.buttons.firstMatch.tap()
    XCTAssertTrue(options.waitForExistence(timeout: 5))
    XCTAssertEqual(field.value as? String, "Blinding Lights The Weeknd")
    options.tap()
    app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "View Album")).firstMatch.tap()
    XCTAssertTrue(app.buttons["release-options"].waitForExistence(timeout: 20))
    app.navigationBars.buttons.firstMatch.tap()
    XCTAssertTrue(song.waitForExistence(timeout: 5))
    song.tap()
    let mini = app.otherElements["miniPlayer"]
    XCTAssertTrue(mini.waitForExistence(timeout: 10))
    mini.staticTexts.matching(NSPredicate(format: "label CONTAINS[cd] %@", "Blinding Lights")).firstMatch.tap()
    XCTAssertTrue(app.buttons["playerMore"].waitForExistence(timeout: 5))
    let more = app.descendants(matching: .any).matching(identifier: "playerMore").firstMatch
    let playerCapture = XCTAttachment(screenshot: app.screenshot())
    playerCapture.name = "Player before catalogue action"; playerCapture.lifetime = .keepAlways; add(playerCapture)
    more.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
    XCTAssertTrue(app.buttons["View Artist"].waitForExistence(timeout: 5))
    app.buttons["View Artist"].tap()
    XCTAssertTrue(app.buttons["artist-favorite"].waitForExistence(timeout: 20))
    XCTAssertFalse(app.buttons["playerMore"].exists)
    app.navigationBars.buttons.firstMatch.tap()
    XCTAssertTrue(song.waitForExistence(timeout: 5))
    XCTAssertFalse(app.buttons["playerMore"].exists)
    XCTAssertTrue(mini.exists)
  }

  @MainActor
  func testCatalogueMenusPreserveTheArtistAlbumBackStack() {
    let app = XCUIApplication()
    app.launchArguments = ["--ui-test-local-library", "-AppleLanguages", "(en)"]
    app.launch()
    app.tabBars.firstMatch.buttons["Search"].tap()
    let field = app.searchFields["Artists, songs, lyrics and more"]
    field.tap(); field.typeText("The Weeknd\n")
    let filter = app.buttons["searchFilter-Artists"]
    XCTAssertTrue(filter.waitForExistence(timeout: 25)); filter.tap()
    let artist = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@ AND label BEGINSWITH %@", "browseResult-", "The Weeknd,")).firstMatch
    XCTAssertTrue(artist.waitForExistence(timeout: 25)); artist.tap()
    let favorite = app.buttons["artist-favorite"]
    XCTAssertTrue(favorite.waitForExistence(timeout: 25))
    func openFirstTrackAlbum() {
      let options = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Options for ")).firstMatch
      if !options.isHittable { app.swipeUp() }
      XCTAssertTrue(options.waitForExistence(timeout: 5)); options.tap()
      let album = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "View Album")).firstMatch
      XCTAssertTrue(album.waitForExistence(timeout: 5)); album.tap()
      XCTAssertTrue(app.buttons["release-options"].waitForExistence(timeout: 25))
    }
    openFirstTrackAlbum()
    let artistLink = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "The Weeknd")).firstMatch
    XCTAssertTrue(artistLink.waitForExistence(timeout: 5)); artistLink.tap()
    XCTAssertTrue(favorite.waitForExistence(timeout: 25))
    openFirstTrackAlbum()
    app.navigationBars.buttons.firstMatch.tap()
    XCTAssertTrue(favorite.waitForExistence(timeout: 5))
    app.navigationBars.buttons.firstMatch.tap()
    XCTAssertTrue(app.buttons["release-options"].waitForExistence(timeout: 5))
    app.navigationBars.buttons.firstMatch.tap()
    XCTAssertTrue(favorite.waitForExistence(timeout: 5))
    app.navigationBars.buttons.firstMatch.tap()
    XCTAssertTrue(field.waitForExistence(timeout: 5))
    XCTAssertEqual(field.value as? String, "The Weeknd")
    XCTAssertFalse(app.buttons["miniNext"].exists)
  }

  @MainActor
  func testPopularSongsAndAlbumsKeepTheirIdentityInNativeSearchResults() {
    let app = XCUIApplication()
    app.launchArguments = ["--ui-test-local-library", "-AppleLanguages", "(en)"]
    app.launch()
    app.tabBars.firstMatch.buttons["Search"].tap()
    func enter(_ query: String) {
      let field = app.searchFields["Artists, songs, lyrics and more"]
      XCTAssertTrue(field.waitForExistence(timeout: 5))
      field.tap()
      let clear = field.buttons["Clear text"]
      if clear.exists { clear.tap() }
      field.typeText(query + "\n")
      XCTAssertTrue(app.buttons["searchFilter-All"].waitForExistence(timeout: 20))
      XCTAssertFalse(app.segmentedControls["searchScope"].exists)
      XCTAssertFalse(app.keyboards.firstMatch.exists)
    }
    func capture(_ title: String) {
      let attachment = XCTAttachment(screenshot: app.screenshot())
      attachment.name = title
      attachment.lifetime = .keepAlways
      add(attachment)
    }
    for (query, title, artist) in [
      ("Blinding Lights The Weeknd", "Blinding Lights", "Weeknd"),
      ("Rolling in the Deep Adele", "Rolling in the Deep", "Adele"),
      ("Thriller Michael Jackson", "Thriller", "Michael Jackson"),
      ("God's Plan Drake", "God's Plan", "Drake"),
    ] {
      enter(query)
      let song = app.buttons.matching(NSPredicate(
        format: "identifier BEGINSWITH %@ AND label CONTAINS[cd] %@ AND label CONTAINS[cd] %@",
        "searchSong-", title, artist)).firstMatch
      XCTAssertTrue(song.waitForExistence(timeout: 25), query)
      XCTAssertEqual(song.frame.height, 76, accuracy: 1)
      XCTAssertFalse(app.staticTexts["Top result"].exists)
      capture("Search song " + title)
    }
    for (query, title, artist, firstTrack) in [
      ("21 Adele", "21", "Adele", "Rolling in the Deep"),
      ("Discovery Daft Punk", "Discovery", "Daft Punk", "One More Time"),
      ("Random Access Memories Daft Punk", "Random Access Memories", "Daft Punk", "Give Life Back to Music"),
    ] {
      enter(query)
      app.buttons["searchFilter-Albums"].tap()
      let album = app.buttons.matching(NSPredicate(
        format: "identifier BEGINSWITH %@ AND label CONTAINS[cd] %@ AND label CONTAINS[cd] %@",
        "browseResult-", title, artist)).firstMatch
      XCTAssertTrue(album.waitForExistence(timeout: 25), query)
      XCTAssertEqual(album.frame.height, 76, accuracy: 1)
      capture("Search album " + title)
      album.tap()
      XCTAssertTrue(app.staticTexts[firstTrack].firstMatch.waitForExistence(timeout: 25), title)
      XCTAssertFalse(app.buttons["miniNext"].exists)
      capture("Search opened album " + title)
      app.navigationBars.buttons.element(boundBy: 0).tap()
      XCTAssertTrue(album.waitForExistence(timeout: 5))
      XCTAssertEqual(app.searchFields["Artists, songs, lyrics and more"].value as? String, query)
    }
  }
  @MainActor
  func testNativeAlbumSearchFiltersClearsAndClosesWithoutChangingTheAlbum() {
    let app = XCUIApplication()
    app.launchArguments = ["--ui-test-detail-browse-id=MPREb_YWjvGjCFaW6"]
    app.launch()
    let openSearch = app.buttons["Search this list"]
    XCTAssertTrue(openSearch.waitForExistence(timeout: 20))
    openSearch.tap()
    let search = app.searchFields["Search this list"]
    XCTAssertTrue(search.waitForExistence(timeout: 5))
    search.typeText("Cry For Me")
    let cry = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Options for Cry For Me by ")).firstMatch
    XCTAssertTrue(cry.waitForExistence(timeout: 5))
    XCTAssertFalse(app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Options for Wake Me Up by ")).firstMatch.exists)
    let capture = XCTAttachment(screenshot: app.screenshot())
    capture.name = "Native album search"
    capture.lifetime = .keepAlways
    add(capture)
    search.buttons["Clear text"].tap()
    XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Options for Wake Me Up by ")).firstMatch.waitForExistence(timeout: 5))
    openSearch.tap()
    XCTAssertTrue(search.waitForNonExistence(timeout: 5))
    XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5))
    XCTAssertTrue(app.buttons["Open artist The Weeknd"].exists)
  }
  @MainActor
  func testNativeSongHoldDoesNotPlayAndItsActionDismissesTheKeyboard() {
    let app = XCUIApplication()
    app.launchArguments = ["--ui-test-local-library", "-AppleLanguages", "(en)"]
    app.launch()
    openLocalMusic(app)
    app.buttons["importedFolder-Songs"].tap()
    XCTAssertTrue(app.buttons["libraryTrack-local-audit-one"].waitForExistence(timeout: 5))
    app.swipeDown()
    let search = app.searchFields["Search songs"]
    XCTAssertTrue(search.waitForExistence(timeout: 5))
    search.tap()
    search.typeText("First")
    XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 3))
    let track = app.buttons["libraryTrack-local-audit-one"]
    XCTAssertTrue(track.waitForExistence(timeout: 3))
    track.press(forDuration: 0.7)
    let next = app.buttons["Play next"]
    XCTAssertTrue(next.waitForExistence(timeout: 5))
    XCTAssertFalse(app.buttons["miniNext"].exists)
    XCTAssertFalse(app.otherElements["songOptionsDrawer"].exists)
    let capture = XCTAttachment(screenshot: app.screenshot())
    capture.name = "Native song menu while searching local music"
    capture.lifetime = .keepAlways
    add(capture)
    next.tap()
    XCTAssertTrue(next.waitForNonExistence(timeout: 5))
    XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5))
    XCTAssertTrue(app.buttons["miniNext"].waitForExistence(timeout: 5))
    search.tap()
    search.buttons["Clear text"].tap()
    search.typeText("Other")
    app.buttons["songOptions-local-audit-other"].tap()
    XCTAssertTrue(next.waitForExistence(timeout: 5))
    next.tap()
    XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5))
  }
  @MainActor
  func testHomeAlbumTapPreservesItsIdentityWhileOpeningTheNativeDestination() {
    let app = XCUIApplication()
    app.launchArguments = ["--ui-test-browse-menu", "-AppleLanguages", "(en)"]
    app.launch()
    let card = app.buttons["browseCard-MPREb_YWjvGjCFaW6"]
    XCTAssertTrue(card.waitForExistence(timeout: 10))
    XCTAssertFalse(app.buttons["songCard-wnTz65qqxI0"].exists)
    card.tap()
    XCTAssertTrue(app.staticTexts["Hurry Up Tomorrow"].firstMatch.waitForExistence(timeout: 5))
    XCTAssertTrue(app.staticTexts["Cry For Me"].firstMatch.waitForExistence(timeout: 20))
    XCTAssertFalse(app.buttons["miniNext"].exists, "Opening an album must not play its preview video")
    let capture = XCTAttachment(screenshot: app.screenshot())
    capture.name = "Home album native zoom destination"
    capture.lifetime = .keepAlways
    add(capture)
    app.navigationBars.buttons.element(boundBy: 0).tap()
    XCTAssertTrue(card.waitForExistence(timeout: 5))
  }
  @MainActor
  func testHomeAlbumHoldLoadsActionsAndOpensTheSameAlbumAfterDismissal() {
    let app = XCUIApplication()
    app.launchArguments = ["--ui-test-browse-menu"]
    app.launch()
    let card = app.buttons["browseCard-MPREb_YWjvGjCFaW6"]
    XCTAssertTrue(card.waitForExistence(timeout: 10))
    card.press(forDuration: 0.7)
    XCTAssertTrue(app.buttons["Play"].waitForExistence(timeout: 5))
    XCTAssertFalse(app.otherElements["collectionOptionsDrawer"].exists)
    XCTAssertTrue(app.buttons["Shuffle"].exists)
    XCTAssertTrue(app.buttons["Download all"].exists)
    XCTAssertTrue(app.buttons["Share"].exists)
    let capture = XCTAttachment(screenshot: app.screenshot())
    capture.name = "Native iOS held album menu"
    capture.lifetime = .keepAlways
    add(capture)
    app.buttons["Open album"].tap()
    XCTAssertTrue(app.buttons["Download all"].waitForNonExistence(timeout: 5))
    XCTAssertTrue(app.buttons["Open artist The Weeknd"].waitForExistence(timeout: 20))
    app.buttons["Back"].firstMatch.tap()
    XCTAssertTrue(card.waitForExistence(timeout: 5))
  }
  @MainActor
  func testAlbumOverflowUsesTheAnimatedCollectionMenuWithPageActions() {
    let app = XCUIApplication()
    app.launchArguments = ["--ui-test-detail-browse-id=MPREb_YWjvGjCFaW6"]
    app.launch()
    let more = app.buttons["More"].firstMatch
    XCTAssertTrue(more.waitForExistence(timeout: 20))
    more.tap()
    let drawer = app.otherElements["collectionOptionsDrawer"]
    XCTAssertTrue(drawer.waitForExistence(timeout: 5))
    XCTAssertTrue(drawer.buttons["Play next"].exists)
    XCTAssertTrue(drawer.buttons["Add to queue"].exists)
    XCTAssertTrue(drawer.buttons["Download all"].exists)
    XCTAssertTrue(drawer.buttons["Share"].exists)
    XCTAssertFalse(drawer.buttons["Play"].exists)
    XCTAssertFalse(drawer.buttons["Shuffle"].exists)
    let capture = XCTAttachment(screenshot: app.screenshot())
    capture.name = "Album overflow with Android actions and animated drawer"
    capture.lifetime = .keepAlways
    add(capture)
    drawer.buttons["Play next"].tap()
    XCTAssertTrue(drawer.waitForNonExistence(timeout: 5))
    XCTAssertTrue(more.exists)
  }
  @MainActor
  func testDownloadedCollectionDeletionRequiresItsSecondActionAndKeepsOtherTracks() {
    let app = XCUIApplication()
    app.launchArguments = ["--ui-test-download-library", "-AppleLanguages", "(en)"]
    app.launch()
    app.buttons["Downloads"].tap()
    app.buttons["downloadFolder-Playlists"].tap()
    app.buttons["downloadCollection-VL-audit-offline-mix"].tap()
    app.buttons["collectionDownload-VL-audit-offline-mix"].tap()
    XCTAssertTrue(app.buttons["Only Remove Download"].waitForExistence(timeout: 5))
    XCTAssertTrue(app.buttons["downloadTrack-local-audit-two"].exists, "No file is removed before confirming")
    app.buttons["Only Remove Download"].tap()
    XCTAssertTrue(app.buttons["downloadCollection-VL-audit-offline-mix"].waitForNonExistence(timeout: 5))
    app.navigationBars.buttons.element(boundBy: 0).tap()
    app.buttons["downloadFolder-Songs"].tap()
    XCTAssertTrue(app.buttons["downloadTrack-local-audit-one"].waitForExistence(timeout: 5))
    XCTAssertFalse(app.buttons["downloadTrack-local-audit-two"].exists)
    XCTAssertFalse(app.buttons["downloadTrack-local-audit-other"].exists)
  }
  @MainActor
  func testDownloadedTrackSelectionAndOverlappingCollectionsStayIndependent() {
    let app = XCUIApplication()
    app.launchArguments = ["--ui-test-download-library", "-AppleLanguages", "(en)"]
    app.launch()
    app.buttons["Downloads"].tap()
    app.buttons["downloadFolder-Songs"].tap()
    app.buttons["Download options"].tap()
    app.buttons["Select"].tap()
    app.buttons["downloadTrack-local-audit-one"].tap()
    XCTAssertTrue(app.staticTexts["1 selected"].exists)
    app.buttons["downloadSelectAll"].tap()
    XCTAssertTrue(app.staticTexts["3 selected"].exists)
    app.buttons["Done"].tap()
    XCTAssertFalse(app.buttons["downloadDeleteSelected"].exists)
    app.buttons["Download options"].tap()
    app.buttons["Select"].tap()
    app.buttons["downloadTrack-local-audit-one"].tap()
    app.buttons["downloadDeleteSelected"].tap()
    app.buttons["Delete download"].tap()
    XCTAssertTrue(app.buttons["downloadTrack-local-audit-one"].waitForNonExistence(timeout: 5))
    app.navigationBars.buttons.element(boundBy: 0).tap()
    app.buttons["downloadFolder-Playlists"].tap()
    app.buttons["downloadCollection-VL-audit-offline-mix"].tap()
    XCTAssertTrue(app.buttons["downloadTrack-local-audit-two"].waitForExistence(timeout: 5))
    XCTAssertTrue(app.buttons["downloadTrack-local-audit-other"].exists)
  }
  @MainActor
  func testDownloadsUseCollectionTabsAndKeepTransfersAccessible() {
    let app = XCUIApplication()
    app.launchArguments = ["--ui-test-download-library", "-AppleLanguages", "(en)"]
    app.launch()
    app.buttons["Downloads"].tap()
    app.buttons["downloadFolder-Artists"].tap()
    let artist = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@ AND label CONTAINS %@", "downloadCollection-", "Reference Artist")).firstMatch
    XCTAssertTrue(artist.waitForExistence(timeout: 5))
    artist.tap()
    let album = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "libraryArtistAlbum-")).firstMatch
    XCTAssertTrue(album.waitForExistence(timeout: 5))
    let artistCapture = XCTAttachment(screenshot: app.screenshot())
    artistCapture.name = "Downloaded artist uses the shared library artist view"
    artistCapture.lifetime = .keepAlways; add(artistCapture)
    album.tap()
    XCTAssertTrue(app.buttons["downloadTrack-local-audit-one"].waitForExistence(timeout: 5))
    XCTAssertTrue(app.buttons["downloadTrack-local-audit-two"].exists)
    XCTAssertFalse(app.buttons["downloadTrack-local-audit-other"].exists)
    app.navigationBars.buttons.element(boundBy: 0).tap()
    app.buttons["Transfers"].tap()
    XCTAssertTrue(app.staticTexts["Transfer fixture unavailable"].waitForExistence(timeout: 5))
    XCTAssertTrue(app.buttons["Retry"].exists)
    XCTAssertTrue(app.buttons["Dismiss"].exists)
    app.buttons["Done"].tap()
    app.navigationBars.buttons.element(boundBy: 0).tap()
    app.navigationBars.buttons.element(boundBy: 0).tap()
    app.buttons["downloadFolder-Albums"].tap()
    app.buttons["Download options"].tap()
    app.buttons["Grid"].tap()
    XCTAssertTrue(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "downloadCollection-")).firstMatch.waitForExistence(timeout: 5))
  }
  @MainActor
  func testLocalCollectionMenuQueuesItsWholeCollectionAndHeaderKeepsControls() {
    let app = XCUIApplication()
    app.launchArguments = ["--ui-test-local-library", "--ui-test-light", "-AppleLanguages", "(en)"]
    app.launch()
    openLocalMusic(app)
    app.buttons["Artists"].tap()
    let artist = app.buttons["Open artist Reference Artist"]
    XCTAssertTrue(artist.waitForExistence(timeout: 3))
    artist.press(forDuration: 0.7)
    let drawer = app.otherElements["collectionOptionsDrawer"]
    XCTAssertTrue(app.buttons["Add to queue"].waitForExistence(timeout: 5))
    XCTAssertFalse(drawer.exists)
    XCTAssertTrue(app.buttons["Play"].exists)
    XCTAssertTrue(app.buttons["Shuffle"].exists)
    XCTAssertTrue(app.buttons["Add to queue"].exists)
    XCTAssertFalse(app.buttons["Download"].exists)
    let heldCapture = XCTAttachment(screenshot: app.screenshot())
    heldCapture.name = "Native iOS held local artist menu"
    heldCapture.lifetime = .keepAlways
    add(heldCapture)
    app.buttons["Add to queue"].tap()
    XCTAssertTrue(app.buttons["Add to queue"].waitForNonExistence(timeout: 5))
    artist.tap()
    XCTAssertTrue(app.buttons["Play collection"].waitForExistence(timeout: 5))
    XCTAssertTrue(app.buttons["Shuffle collection"].exists)
    XCTAssertTrue(app.buttons["Collection options"].exists)
    let screenshot = XCTAttachment(screenshot: app.screenshot())
    screenshot.name = "Local artist collection header and fixed tabs"
    screenshot.lifetime = .keepAlways
    add(screenshot)
    app.buttons["Collection options"].tap()
    XCTAssertTrue(app.buttons["Play next"].waitForExistence(timeout: 3))
    XCTAssertFalse(drawer.exists)
    let menuCapture = XCTAttachment(screenshot: app.screenshot())
    menuCapture.name = "Local collection header uses the native actions menu"
    menuCapture.lifetime = .keepAlways; add(menuCapture)
    app.buttons["Play next"].tap()
    XCTAssertTrue(app.buttons["Play next"].waitForNonExistence(timeout: 5))
    XCTAssertTrue(app.buttons["Play collection"].exists)
  }
  @MainActor
  func testLocalGridAndSortKeepTheSameTracksAndOptions() {
    let app = XCUIApplication()
    app.launchArguments = ["--ui-test-local-library", "--ui-test-light", "-AppleLanguages", "(en)"]
    app.launch()
    openLocalMusic(app)
    app.buttons["importedFolder-Songs"].tap()
    XCTAssertTrue(app.buttons["libraryTrack-local-audit-one"].waitForExistence(timeout: 5))
    let options = app.buttons["importedMusicOptions"]
    options.tap()
    app.buttons["Grid"].tap()
    let first = app.buttons["importedSong-local-audit-one"]
    let second = app.buttons["importedSong-local-audit-two"]
    XCTAssertTrue(first.waitForExistence(timeout: 5))
    options.tap()
    app.buttons["Title (Z–A)"].tap()
    XCTAssertTrue(second.waitForExistence(timeout: 5))
    XCTAssertLessThan(second.frame.minY, first.frame.minY)
    second.press(forDuration: 0.7)
    XCTAssertFalse(app.otherElements["songOptionsDrawer"].exists)
    XCTAssertTrue(app.buttons["Play next"].waitForExistence(timeout: 3))
    app.buttons["Play next"].tap()
    XCTAssertTrue(app.buttons["Play next"].waitForNonExistence(timeout: 5))
    app.buttons["BackButton"].tap()
    app.buttons["importedFolder-Songs"].tap()
    XCTAssertTrue(second.waitForExistence(timeout: 5))
    XCTAssertLessThan(second.frame.minY, first.frame.minY)
    options.tap()
    app.buttons["List"].tap()
    XCTAssertTrue(app.buttons["libraryTrack-local-audit-two"].waitForExistence(timeout: 5))
    XCTAssertTrue(first.waitForNonExistence(timeout: 5))
    let shot = XCTAttachment(screenshot: app.screenshot())
    shot.name = "Native imported songs, descending order retained after reopening"
    shot.lifetime = .keepAlways; add(shot)
  }

  @MainActor
  func testLocalLibraryGroupsAndSearchKeepTheSelectedCollection() {
    let app = XCUIApplication()
    app.launchArguments = ["--ui-test-local-library", "-AppleLanguages", "(en)"]
    app.launch()
    openLocalMusic(app)
    XCTAssertTrue(app.searchFields["Search local music"].waitForExistence(timeout: 5))
    app.buttons["Artists"].tap()
    app.buttons["Open artist Reference Artist"].tap()
    let first = app.buttons["songOptions-local-audit-one"]
    XCTAssertTrue(first.waitForExistence(timeout: 5))
    XCTAssertFalse(app.buttons["songOptions-local-audit-other"].exists)
    let search = app.searchFields["Search local music"]
    search.tap()
    search.typeText("Other")

    XCTAssertTrue(first.exists)
    XCTAssertTrue(app.buttons["songOptions-local-audit-two"].exists)
    XCTAssertFalse(app.buttons["songOptions-local-audit-other"].exists)
    search.tap()

    search.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 5))
    XCTAssertTrue(first.waitForExistence(timeout: 3))
    app.buttons["Back"].firstMatch.tap()
    XCTAssertTrue(app.buttons["Open artist Reference Artist"].waitForExistence(timeout: 3))
    app.buttons["Albums"].tap()
    app.buttons["Open album Reference Album"].tap()
    XCTAssertTrue(first.waitForExistence(timeout: 3))
    XCTAssertTrue(app.buttons["Import"].exists)
    let settings = app.buttons["Settings"].firstMatch
    XCTAssertTrue(settings.isHittable)
    settings.tap()
    XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5))
    app.buttons["Done"].tap()
    XCTAssertTrue(first.waitForExistence(timeout: 5))
  }
  @MainActor
  func testLocalArtistSearchAndInteractiveReturnPreserveTheCollection() {
    let app = XCUIApplication()
    app.launchArguments = ["--ui-test-local-library", "-AppleLanguages", "(en)"]
    app.launch()
    openLocalMusic(app)
    app.buttons["Artists"].tap()
    let search = app.searchFields["Search local music"]
    search.tap()
    search.typeText("First local track")
    XCTAssertTrue(app.staticTexts["No matches"].waitForExistence(timeout: 3))
    search.buttons["Clear text"].tap()
    let artist = app.buttons["Open artist Reference Artist"]
    artist.tap()
    XCTAssertTrue(app.buttons["songOptions-local-audit-two"].waitForExistence(timeout: 3))
    let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.025, dy: 0.55))
    let short = app.coordinate(withNormalizedOffset: CGVector(dx: 0.10, dy: 0.55))
    start.press(forDuration: 0.1, thenDragTo: short, withVelocity: .slow, thenHoldForDuration: 0.3)
    XCTAssertTrue(app.buttons["Collection options"].isHittable)
    XCTAssertTrue(app.buttons["songOptions-local-audit-two"].exists)
    let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.88, dy: 0.55))
    start.press(forDuration: 0.1, thenDragTo: end)
    XCTAssertTrue(artist.waitForExistence(timeout: 5))
    artist.tap()
    XCTAssertTrue(app.buttons["songOptions-local-audit-two"].waitForExistence(timeout: 3))
    XCTAssertFalse(app.buttons["songOptions-local-audit-other"].exists)
  }
  @MainActor
  func testAlbumCreditPushesTheArtistAndReturnsToTheSameAlbum() {
    let app = XCUIApplication()
    app.launchArguments = ["--ui-test-detail-browse-id=MPREb_YWjvGjCFaW6"]
    app.launch()
    let artist = app.buttons["Open artist The Weeknd"]
    XCTAssertTrue(artist.waitForExistence(timeout: 20))
    artist.tap()
    XCTAssertTrue(app.staticTexts["Albums"].firstMatch.waitForExistence(timeout: 20))
    let capture = XCTAttachment(screenshot: app.screenshot())
    capture.name = "Artist reached from the album credit"
    capture.lifetime = .keepAlways
    add(capture)
    app.buttons["Back"].firstMatch.tap()
    XCTAssertTrue(artist.waitForExistence(timeout: 5))
    XCTAssertTrue(
      app.buttons.matching(
        NSPredicate(
          format: "label BEGINSWITH %@",
          "Options for Cry For Me by ")
      ).firstMatch.exists)
  }
  @MainActor
  func testAlbumTrackOptionsExposeTheSameQueueActionsWithoutStartingPlayback() {
    let app = XCUIApplication()
    app.launchArguments = ["--ui-test-detail-browse-id=MPREb_YWjvGjCFaW6"]
    app.launch()
    let options = app.buttons.matching(
      NSPredicate(
        format: "label BEGINSWITH %@", "Options for Cry For Me by ")
    ).firstMatch
    for _ in 0..<8 {
      if options.exists && options.isHittable { break }
      app.swipeUp()
    }
    XCTAssertTrue(options.waitForExistence(timeout: 20))
    options.tap()
    let drawer = app.otherElements["songOptionsDrawer"]
    XCTAssertTrue(drawer.waitForExistence(timeout: 5))
    XCTAssertTrue(app.buttons["Start radio"].exists)
    XCTAssertTrue(app.buttons["Play next"].exists)
    XCTAssertTrue(app.buttons["Add to queue"].exists)
    app.buttons["Play next"].tap()
    XCTAssertTrue(drawer.waitForNonExistence(timeout: 5))
    XCTAssertTrue(options.exists)
  }
  @MainActor
  func testSearchResultAndOutsideTapsDismissTheKeyboardWithoutSubmitting() {
    let app = XCUIApplication()
    app.launchArguments = ["--ui-test-search"]
    app.launch()
    let options = app.buttons.matching(
      NSPredicate(format: "identifier BEGINSWITH %@", "songOptions-")
    ).firstMatch
    guard options.waitForExistence(timeout: 20) else {
      XCTFail("Search results missing")
      return
    }
    let field = app.textFields.firstMatch
    field.tap()
    XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 3))

    app.coordinate(withNormalizedOffset: .zero).withOffset(
      CGVector(dx: 8, dy: field.frame.midY)
    ).tap()
    XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5))
    XCTAssertFalse(
      app.descendants(matching: .any).matching(identifier: "Play next").firstMatch.exists)
    field.tap()
    XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 3))
    let selectedArtist = options.label.components(separatedBy: " by ").last ?? ""
    let resultPoint = app.coordinate(withNormalizedOffset: .zero).withOffset(
      CGVector(dx: 110, dy: options.frame.midY))
    resultPoint.tap()
    XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5))
    let mini = app.otherElements["miniPlayer"]
    XCTAssertTrue(mini.waitForExistence(timeout: 8))
    XCTAssertTrue(mini.staticTexts[selectedArtist].exists)
    field.tap()
    XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 3))
    options.tap()
    XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5))
    XCTAssertTrue(
      app.descendants(matching: .any).matching(identifier: "Play next").firstMatch
        .waitForExistence(timeout: 5))
  }

  @MainActor
  func testSystemPublicationFollowsLeavingAndReturningToTheApp() {
    let app = XCUIApplication()
    app.launchArguments = [
      "--ui-test-player", "--ui-test-now-playing-audit", "--ui-test-position=60",
    ]
    app.launch()
    XCTAssertTrue(app.buttons["playerTransportToggle"].waitForExistence(timeout: 20))
    RunLoop.current.run(until: Date().addingTimeInterval(2))
    XCUIDevice.shared.press(.home)
    XCTAssertTrue(app.wait(for: .runningBackground, timeout: 5))
    RunLoop.current.run(until: Date().addingTimeInterval(1))
    app.activate()
    XCTAssertTrue(app.wait(for: .runningForeground, timeout: 5))
    RunLoop.current.run(until: Date().addingTimeInterval(2))
    XCUIDevice.shared.press(.home)
    XCTAssertTrue(app.wait(for: .runningBackground, timeout: 5))
    RunLoop.current.run(until: Date().addingTimeInterval(1))
    app.activate()
    XCTAssertTrue(app.wait(for: .runningForeground, timeout: 5))
  }

  @MainActor
  func testFirstLyricsEntryAndReopeningKeepThePausedPhraseInTheViewport() {
    let app = XCUIApplication()
    app.launchArguments = ["--ui-test-player", "--ui-test-adele-reference",
      "--ui-test-position=62", "--ui-test-paused", "-AppleLanguages", "(en)"]
    app.launch()
    let lyrics = app.buttons["playerLyrics"]
    XCTAssertTrue(lyrics.waitForExistence(timeout: 30))
    let position = app.sliders["Playback position"]
    XCTAssertTrue(position.waitForExistence(timeout: 30))
    let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "enabled == true"), object: position)
    XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 45), .completed)
    position.adjust(toNormalizedSliderPosition: 0.27)
    var focusedID: String?
    for pass in 0..<3 {
      lyrics.tap()
      let viewport = app.scrollViews["lyricsViewport"]
      XCTAssertTrue(viewport.waitForExistence(timeout: 20))
      let current = app.descendants(matching: .any).matching(NSPredicate(
        format: "identifier BEGINSWITH %@ AND value == %@", "lyricRow-", "Current lyric")).firstMatch
      XCTAssertTrue(current.waitForExistence(timeout: 20))
      XCTAssertNotEqual(current.identifier, "lyricRow-0", "The reference must be at the requested middle passage, not the introductory gap")
      XCTAssertTrue(viewport.frame.intersects(current.frame), "The initial focused phrase must have been positioned inside the panel")
      if let focusedID { XCTAssertEqual(current.identifier, focusedID) }
      else { focusedID = current.identifier }
      let capture = XCTAttachment(screenshot: app.screenshot())
      capture.name = "Lyrics entry \(pass + 1), paused at the same phrase"
      capture.lifetime = .keepAlways; add(capture)
      if pass < 2 {
        if app.buttons["playerTabletRepeat"].exists { lyrics.tap() }
        else { app.buttons["Return to player"].tap() }
        XCTAssertTrue(lyrics.waitForExistence(timeout: 5))
      }
    }
    if app.buttons["playerTabletRepeat"].exists { lyrics.tap() }
        else { app.buttons["Return to player"].tap() }
    let transport = app.buttons["playerTransportToggle"]
    XCTAssertTrue(transport.waitForExistence(timeout: 5)); transport.tap()
    lyrics.tap()
    RunLoop.current.run(until: Date().addingTimeInterval(8))
  }

  @MainActor
  func testLineSyncedReferenceHandsOverWithoutKeepingThePreviousLineWhite() {
    let app = XCUIApplication()
    app.launchArguments = [
      "--ui-test-player", "--ui-test-lyrics", "--ui-test-natalie-reference",
      "--ui-test-position=19.9", "--ui-test-paused",
    ]
    app.launch()
    XCTAssertTrue(app.buttons["Return to player"].waitForExistence(timeout: 20))
    let first = app.descendants(matching: .any).matching(identifier: "lyricRow-1").firstMatch
    let second = app.descendants(matching: .any).matching(identifier: "lyricRow-2").firstMatch
    XCTAssertTrue(first.waitForExistence(timeout: 15))
    XCTAssertEqual(first.value as? String, "Current lyric")
    let initial = XCTAttachment(screenshot: app.screenshot())
    initial.name = "Natalie line timing before handover"
    initial.lifetime = .keepAlways
    add(initial)
    let play = app.buttons["playerTransportToggle"]
    XCTAssertTrue(play.waitForNonExistence(timeout: 8))
    app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.85)).tap()
    XCTAssertTrue(play.waitForExistence(timeout: 3))
    play.tap()
    let predicate = NSPredicate(format: "value == %@", "Current lyric")
    expectation(for: predicate, evaluatedWith: second)
    waitForExpectations(timeout: 6)
    XCTAssertNotEqual(first.value as? String, "Current lyric")
    RunLoop.current.run(until: Date().addingTimeInterval(1))
    let settled = XCTAttachment(screenshot: app.screenshot())
    settled.name = "Natalie line timing after handover"
    settled.lifetime = .keepAlways
    add(settled)
    RunLoop.current.run(until: Date().addingTimeInterval(6))
  }

  @MainActor
  func testAppleReferenceChorusKeepsItsWordTimingDuringTheHandover() {
    let app = XCUIApplication()
    app.launchArguments = [
      "--ui-test-player", "--ui-test-lyrics", "--ui-test-adele-reference",
      "--ui-test-position=62", "--ui-test-paused",
    ]
    app.launch()
    let header = app.buttons["Return to player"]
    XCTAssertTrue(header.waitForExistence(timeout: 20))
    let chorus = app.descendants(matching: .any).matching(identifier: "We could've had it all")
      .firstMatch
    XCTAssertTrue(chorus.waitForExistence(timeout: 15), app.debugDescription)
    let backing = app.descendants(matching: .any).matching(
      identifier: "You're gonna wish you never had met me"
    ).firstMatch
    XCTAssertTrue(
      backing.waitForExistence(timeout: 5), "Backing vocals should omit their enclosing markers")
    let before = XCTAttachment(screenshot: app.screenshot())
    before.name = "Apple reference chorus before its last word ends"
    before.lifetime = .keepAlways
    add(before)
    let play = app.buttons["playerTransportToggle"]
    XCTAssertTrue(play.waitForNonExistence(timeout: 8))
    app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.85)).tap()
    guard play.waitForExistence(timeout: 3) else {
      XCTFail("Lyrics controls did not reappear")
      return
    }
    play.tap()
    let next = app.descendants(matching: .any).matching(identifier: "Rolling in the deep")
      .firstMatch
    let captureRoot = FileManager.default.temporaryDirectory.appendingPathComponent(
      "apple-reference-last-word", isDirectory: true)
    try? FileManager.default.createDirectory(at: captureRoot, withIntermediateDirectories: true)
    print("APPLE_REFERENCE_CAPTURES \(captureRoot.path)")
    var lowestTop = Double.greatestFiniteMagnitude
    var rebound = 0.0
    for index in 0..<18 {
      RunLoop.current.run(until: Date().addingTimeInterval(0.12))
      if next.exists {
        let y = next.frame.minY
        lowestTop = min(lowestTop, y)
        rebound = max(rebound, y - lowestTop)
        print("APPLE_REFERENCE_HANDOVER step=\(index) nextTop=\(y) rebound=\(rebound)")
      }
      let screenshot = app.screenshot()
      try? screenshot.pngRepresentation.write(
        to: captureRoot.appendingPathComponent(String(format: "%02d.png", index)))
      let shot = XCTAttachment(screenshot: screenshot)
      shot.name = "Apple reference last-word handover \(index)"
      shot.lifetime = .keepAlways
      add(shot)
    }
    XCTAssertTrue(app.staticTexts["Adele"].firstMatch.exists)
    XCTAssertTrue(header.exists)
    XCTAssertLessThan(
      rebound, 8, "Removing the outgoing backing vocal must not bounce the next line")
  }

  @MainActor
  func testArtworkAndCreditsMoveIntoTheLyricsAndQueueHeader() {
    let app = XCUIApplication()
    app.launchArguments = ["--ui-test-player", "--ui-test-paused", "--ui-test-position=72.082"]
    app.launch()
    let lyrics = app.buttons["playerLyrics"]
    XCTAssertTrue(lyrics.waitForExistence(timeout: 20))
    let volume = app.sliders["playerSimulatorVolume"]
    XCTAssertTrue(volume.exists)
    XCTAssertTrue(volume.isHittable)
    let beforeVolume = volume.value as? String
    volume.adjust(toNormalizedSliderPosition: 0.25)
    XCTAssertNotEqual(volume.value as? String, beforeVolume)
    let progress = app.sliders["Playback position"]
    XCTAssertTrue(progress.exists, "The playback slider must expose the native adjustable control")
    let beforePosition = progress.value as? String
    progress.adjust(toNormalizedSliderPosition: 0.65)
    XCTAssertNotEqual(progress.value as? String, beforePosition)
    XCTAssertTrue(app.buttons["playerTransportToggle"].exists)
    let volumeCapture = XCTAttachment(screenshot: app.screenshot())
    volumeCapture.name = "Player simulator volume visible and adjusted"
    volumeCapture.lifetime = .keepAlways
    add(volumeCapture)
    let more = app.buttons["playerMore"]
    XCTAssertEqual(app.buttons.matching(identifier: "playerMore").count, 1)
    let expandedCreditsY = more.frame.midY
    lyrics.tap()
    let back = app.buttons["Return to player"]
    XCTAssertTrue(back.waitForExistence(timeout: 5))
    XCTAssertTrue(app.scrollViews["lyricsViewport"].waitForExistence(timeout: 5))
    XCTAssertEqual(app.buttons.matching(identifier: "playerMore").count, 1)
    XCTAssertEqual(back.frame.width, 72, accuracy: 1)
    XCTAssertEqual(back.frame.height, 72, accuracy: 1)
    XCTAssertLessThan(more.frame.midY, back.frame.maxY)
    back.tap()
    XCTAssertTrue(back.waitForNonExistence(timeout: 5))
    XCTAssertEqual(more.frame.midY, expandedCreditsY, accuracy: 2)
    app.buttons["playerQueue"].tap()
    XCTAssertTrue(back.waitForExistence(timeout: 5))
    XCTAssertEqual(back.frame.width, 72, accuracy: 1)
    XCTAssertTrue(app.staticTexts["queueUpcomingTitle"].waitForExistence(timeout: 5))
    XCTAssertEqual(app.buttons.matching(identifier: "playerMore").count, 1)
    XCTAssertTrue(app.buttons["queue-shuffle"].exists)
    XCTAssertTrue(app.buttons["Audio"].exists)
    back.tap()
    XCTAssertTrue(back.waitForNonExistence(timeout: 5))
    XCTAssertEqual(more.frame.midY, expandedCreditsY, accuracy: 2)
  }

  @MainActor
  func testPlayerPaneSurvivesRapidReopeningWithoutDuplicateHeaderActions() {
    let app = XCUIApplication()
    app.launchArguments = ["--ui-test-player", "--ui-test-music-library", "--ui-test-static-artwork",
      "--ui-test-position=72.082"]
    app.launch()
    let lyrics = app.buttons["playerLyrics"]
    XCTAssertTrue(lyrics.waitForExistence(timeout: 20))
    lyrics.tap(withNumberOfTaps: 3, numberOfTouches: 1)
    let viewport = app.scrollViews["lyricsViewport"]
    XCTAssertTrue(viewport.waitForExistence(timeout: 5))
    XCTAssertTrue(viewport.isHittable, "Reopening a departing panel must restore its opacity and position")
    XCTAssertEqual(app.buttons.matching(identifier: "playerMore").count, 1)
    let back = app.buttons["Return to player"]
    back.tap()
    XCTAssertTrue(back.waitForNonExistence(timeout: 5))
    app.buttons["playerQueue"].tap()
    let upcoming = app.staticTexts["queueUpcomingTitle"]
    XCTAssertTrue(upcoming.waitForExistence(timeout: 5))
    XCTAssertTrue(upcoming.isHittable)
    XCTAssertEqual(app.buttons.matching(identifier: "playerMore").count, 1)
    let capture = XCTAttachment(screenshot: app.screenshot())
    capture.name = "Queue after rapid lyrics reopening"
    capture.lifetime = .keepAlways
    add(capture)
    lyrics.tap()
    XCTAssertTrue(viewport.waitForExistence(timeout: 5))
    XCTAssertTrue(upcoming.waitForNonExistence(timeout: 5))
    XCTAssertTrue(back.exists)
    app.buttons["playerQueue"].tap()
    XCTAssertTrue(upcoming.waitForExistence(timeout: 5))
    XCTAssertTrue(viewport.waitForNonExistence(timeout: 5))
    XCTAssertTrue(back.exists)
    XCTAssertEqual(app.buttons.matching(identifier: "playerMore").count, 1)
  }

  @MainActor
  func testCatalogueLoadingKeepsNativeBackAndRetriesWithoutStartingPlayback() {
    let app = XCUIApplication()
    app.launchArguments = ["--ui-test-catalogue-loading", "-AppleLanguages", "(en)"]
    app.launch()
    func openCard(_ id: String) {
      let card = app.buttons["browseCard-" + id]
      for _ in 0..<6 {
        if card.exists && card.isHittable { break }
        app.swipeUp()
      }
      XCTAssertTrue(card.isHittable)
      card.tap()
    }
    let artist = app.buttons["browseCard-UC-loading"]
    XCTAssertTrue(artist.waitForExistence(timeout: 10)); artist.tap()
    XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "catalogue-loading-UC-loading").firstMatch.waitForExistence(timeout: 2))
    XCTAssertTrue(app.navigationBars.buttons.firstMatch.exists)
    XCTAssertFalse(app.buttons["artist-favorite"].exists)
    XCTAssertTrue(app.buttons["artist-favorite"].waitForExistence(timeout: 10))
    app.navigationBars.buttons.firstMatch.tap()
    openCard("UC-retry")
    let retryButton = app.buttons["Retry"]
    XCTAssertTrue(retryButton.waitForExistence(timeout: 10))
    XCTAssertTrue(app.navigationBars.buttons.firstMatch.exists)
    retryButton.tap()
    XCTAssertTrue(app.buttons["artist-favorite"].waitForExistence(timeout: 10))
    app.navigationBars.buttons.firstMatch.tap()
    openCard("MPRE-loading")
    XCTAssertTrue(app.navigationBars.buttons.firstMatch.waitForExistence(timeout: 2))
    app.navigationBars.buttons.firstMatch.tap()
    XCTAssertTrue(app.navigationBars["Home"].waitForExistence(timeout: 5))
    XCTAssertFalse(app.buttons["release-options"].exists)
    XCTAssertFalse(app.buttons["miniNext"].exists)
  }

  @MainActor
  func testSettingsSearchKeepsDependentOptionsAndNavigationConsistent() {
    let app = XCUIApplication()
    app.launchArguments = ["--ui-test-local-library", "-AppleLanguages", "(en)"]
    app.launch()
    let settings = app.descendants(matching: .any).matching(identifier: "accountSettings").firstMatch
    XCTAssertTrue(settings.waitForExistence(timeout: 10))
    settings.tap()
    let search = app.searchFields["Search settings"]
    XCTAssertTrue(search.waitForExistence(timeout: 5))
    let initial = XCTAttachment(screenshot: app.screenshot())
    initial.name = "Settings cards and native search"
    initial.lifetime = .keepAlways
    add(initial)
    search.tap()
    search.typeText("canvas")
    let canvas = app.switches["settings-animatedCanvas"]
    let cellular = app.switches["settings-canvasOverCellular"]
    XCTAssertTrue(canvas.waitForExistence(timeout: 5))
    XCTAssertTrue(cellular.exists)
    XCTAssertFalse(app.buttons["settings-sources"].exists)
    canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
    XCTAssertTrue(cellular.waitForNonExistence(timeout: 5))
    XCTAssertTrue(canvas.exists)
    canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
    XCTAssertTrue(cellular.waitForExistence(timeout: 5))
    search.tap()
    search.buttons["Clear text"].tap()
    search.typeText("musicplay\n")
    XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5))
    app.buttons["settings-audioEffects"].tap()
    XCTAssertTrue(app.navigationBars["Audio effects"].waitForExistence(timeout: 5))
    XCTAssertTrue(app.switches["settings-effectsShortcut"].exists)
    XCTAssertTrue(app.sliders["settings-speed"].exists)
    XCTAssertTrue(app.sliders["settings-pitch"].exists)
    XCTAssertTrue(app.switches["settings-effect-reverb"].exists)
    XCTAssertFalse(app.switches["settings-animatedCanvas"].exists)
    let effects = XCTAttachment(screenshot: app.screenshot())
    effects.name = "MusicPlay settings share the player controls"
    effects.lifetime = .keepAlways
    add(effects)
    app.navigationBars.buttons.element(boundBy: 0).tap()
    XCTAssertTrue(search.waitForExistence(timeout: 5))
    XCTAssertEqual(search.value as? String, "musicplay")
    search.tap()
    search.buttons["Clear text"].tap()
    search.typeText("sources")
    app.buttons["settings-sources"].tap()
    XCTAssertTrue(app.navigationBars["Sources"].waitForExistence(timeout: 5))
    XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Always on")).firstMatch.exists)
    XCTAssertTrue(app.staticTexts["Local Music"].exists)
    let sources = XCTAttachment(screenshot: app.screenshot())
    sources.name = "Sources cards and fixed YouTube source"
    sources.lifetime = .keepAlways
    add(sources)
    app.navigationBars.buttons.element(boundBy: 0).tap()
    XCTAssertEqual(search.value as? String, "sources")
    search.tap()
    search.buttons["Clear text"].tap()
    search.typeText("lyrics sources")
    app.buttons["settings-lyricsSources"].tap()
    XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5))
    XCTAssertTrue(app.navigationBars["Lyrics sources"].waitForExistence(timeout: 5))
    app.navigationBars.buttons.element(boundBy: 0).tap()
    XCTAssertTrue(search.waitForExistence(timeout: 5))
    XCTAssertEqual(search.value as? String, "lyrics sources")
    search.tap()
    search.buttons["Clear text"].tap()
    search.typeText("nothing matches here\n")
    XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "No Results")).firstMatch.waitForExistence(timeout: 5))
    XCTAssertFalse(app.sliders["settings-speed"].exists)
    app.buttons["Done"].tap()
    XCTAssertTrue(app.navigationBars["Settings"].waitForNonExistence(timeout: 5))
  }

  @MainActor
  func testSettingsAccountAndCacheConfirmationReturnToTheFilteredPage() {
    let app = XCUIApplication()
    app.launchArguments = ["--ui-test-local-library", "-AppleLanguages", "(en)"]
    app.launch()
    app.buttons["Settings"].firstMatch.tap()
    let search = app.searchFields["Search settings"]
    XCTAssertTrue(search.waitForExistence(timeout: 5))
    search.tap()
    search.typeText("ListenBrainz")
    app.buttons["settings-account"].tap()
    XCTAssertTrue(app.navigationBars["Account & integrations"].waitForExistence(timeout: 5))
    XCTAssertTrue(app.switches["settings-listenbrainz-enabled"].exists)
    XCTAssertTrue(app.buttons["settings-youtube-account"].isEnabled)
    app.buttons["settings-listenbrainz-token"].tap()
    XCTAssertTrue(app.alerts["ListenBrainz token"].waitForExistence(timeout: 5))
    XCTAssertTrue(app.secureTextFields["API token"].exists)
    app.alerts["ListenBrainz token"].buttons["Cancel"].tap()
    XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5))
    app.navigationBars.buttons.element(boundBy: 0).tap()
    XCTAssertEqual(search.value as? String, "ListenBrainz")
    search.tap()
    search.buttons["Clear text"].tap()
    search.typeText("clear song cache")
    app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Clear song cache")).firstMatch.tap()
    let confirmation = app.alerts["Clear song cache?"]
    XCTAssertTrue(confirmation.waitForExistence(timeout: 5))
    XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5))
    confirmation.buttons["Cancel"].tap()
    XCTAssertTrue(confirmation.waitForNonExistence(timeout: 5))
    XCTAssertEqual(search.value as? String, "clear song cache")
    XCTAssertFalse(app.images["Song cache cleared"].exists)
  }

  @MainActor
  func testListenBrainzTokenEditingAndConditionalOptionsMatchAndroid() {
    let app = XCUIApplication()
    app.launchArguments = ["--ui-test-local-library", "-AppleLanguages", "(en)"]
    app.launch()
    app.buttons["Settings"].firstMatch.tap()
    app.buttons["settings-account"].tap()
    let enabled = app.switches["settings-listenbrainz-enabled"]
    let primary = app.switches["settings-listenbrainz-primary"]
    XCTAssertTrue(enabled.waitForExistence(timeout: 5))
    XCTAssertEqual(enabled.value as? String, "0")
    XCTAssertFalse(primary.exists)
    enabled.tap()
    let dialog = app.alerts["ListenBrainz token"]
    XCTAssertTrue(dialog.waitForExistence(timeout: 5))
    dialog.secureTextFields["API token"].typeText("fixture-token")
    dialog.buttons["Cancel"].tap()
    XCTAssertEqual(enabled.value as? String, "0")
    enabled.tap()
    XCTAssertTrue(dialog.waitForExistence(timeout: 5))
    XCTAssertEqual(dialog.secureTextFields["API token"].value as? String, "API token")
    dialog.secureTextFields["API token"].typeText("fixture-token")
    dialog.buttons["Save"].tap()
    XCTAssertEqual(enabled.value as? String, "0")
    enabled.tap()
    XCTAssertTrue(primary.waitForExistence(timeout: 5))
    XCTAssertEqual(primary.value as? String, "0")
    primary.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
    XCTAssertEqual(primary.value as? String, "1")
    let capture = XCTAttachment(screenshot: app.screenshot())
    capture.name = "Account settings and ListenBrainz primary artist"
    capture.lifetime = .keepAlways
    add(capture)
    enabled.tap()
    XCTAssertTrue(primary.waitForNonExistence(timeout: 5))
    enabled.tap()
    XCTAssertTrue(primary.waitForExistence(timeout: 5))
    XCTAssertEqual(primary.value as? String, "1")
    app.buttons["settings-listenbrainz-token"].tap()
    XCTAssertTrue(dialog.waitForExistence(timeout: 5))
    XCTAssertNotEqual(dialog.secureTextFields["API token"].value as? String, "API token")
    dialog.buttons["Cancel"].tap()
    enabled.tap()
    XCTAssertEqual(enabled.value as? String, "0")
  }

  @MainActor
  func testSignedInAccountShowsItsProfileAndCancellingSignOutKeepsIt() {
    let app = XCUIApplication()
    app.launchArguments = ["--ui-test-account-management"]
    app.launch()
    app.buttons["Settings"].firstMatch.tap()
    app.buttons["settings-account"].tap()
    XCTAssertTrue(app.staticTexts["Reference account"].waitForExistence(timeout: 5))
    XCTAssertTrue(app.staticTexts["@reference"].exists)
    app.buttons["Sign out"].tap()
    let confirmation = app.alerts["Sign out?"]
    XCTAssertTrue(confirmation.waitForExistence(timeout: 5))
    confirmation.buttons["Cancel"].tap()
    XCTAssertTrue(confirmation.waitForNonExistence(timeout: 5))
    XCTAssertTrue(app.staticTexts["Reference account"].exists)
    let capture = XCTAttachment(screenshot: app.screenshot())
    capture.name = "Signed in account profile and sign out"
    capture.lifetime = .keepAlways
    add(capture)
  }

  @MainActor
  func testNativeTabBarOpensLibrarySearchAndSettings() {
    let app = XCUIApplication()
    app.launchArguments = ["--ui-test-local-library", "-AppleLanguages", "(en)"]
    app.launch()
    let bar = app.tabBars.firstMatch
    XCTAssertTrue(bar.waitForExistence(timeout: 10))
    bar.buttons["Library"].tap()
    XCTAssertTrue(app.staticTexts["Library"].firstMatch.waitForExistence(timeout: 5))
    XCTAssertTrue(bar.buttons["Library"].isSelected)
    app.buttons["Settings"].firstMatch.tap()
    XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5))
    app.buttons["Done"].tap()
    XCTAssertTrue(app.navigationBars["Settings"].waitForNonExistence(timeout: 5))
    bar.buttons["Search"].tap()
    XCTAssertTrue(bar.buttons["Search"].isSelected)
    if app.keyboards.firstMatch.exists {
      app.searchFields.firstMatch.typeText("local\n")
      XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5))
    }
    XCTAssertTrue(bar.buttons["Home"].isHittable)
    bar.buttons["Home"].tap()
    XCTAssertTrue(bar.buttons["Home"].isSelected)
    let capture = XCTAttachment(screenshot: app.screenshot())
    capture.name = "Native Liquid Glass tab bar"
    capture.lifetime = .keepAlways
    add(capture)
  }

  @MainActor
  func testLibraryFoldersAndSignInOpenTheirOwnDestinations() {
    let app = XCUIApplication()
    app.launch()
    app.tabBars.firstMatch.buttons["Library"].tap()
    let downloads = app.buttons["Downloads"].firstMatch
    XCTAssertTrue(downloads.waitForExistence(timeout: 5))
    XCTAssertEqual(downloads.frame.height, 54, accuracy: 1)
    downloads.tap()
    XCTAssertTrue(app.navigationBars["Downloads"].waitForExistence(timeout: 5))
    app.navigationBars.buttons.element(boundBy: 0).tap()
    let signIn = app.buttons["Sign in"].firstMatch
    XCTAssertTrue(signIn.waitForExistence(timeout: 5))
    let capture = XCTAttachment(screenshot: app.screenshot())
    capture.name = "Library folders and signed-out state"
    capture.lifetime = .keepAlways
    add(capture)
    signIn.tap()
    let close = app.buttons["Close sign in"]
    XCTAssertTrue(close.waitForExistence(timeout: 5))
    XCTAssertFalse(app.navigationBars["Settings"].exists)
    close.tap()
    XCTAssertTrue(close.waitForNonExistence(timeout: 5))
  }

  @MainActor
  func testOpeningSearchResultOptionsDoesNotStartItsCoverRecording() {
    let app = XCUIApplication()
    app.launchArguments = ["--ui-test-player", "--ui-test-search", "--ui-test-paused"]
    app.launch()
    let close = app.buttons["Close player"]
    guard close.waitForExistence(timeout: 15) else {
      XCTFail("Player missing")
      return
    }
    close.tap()
    XCTAssertTrue(close.waitForNonExistence(timeout: 5))
    let cover = app.buttons.matching(
      NSPredicate(
        format: "label BEGINSWITH %@",
        "Options for Blinding Lights by Revelries")
    ).firstMatch
    for _ in 0..<8 {
      let miniTop = app.otherElements["miniPlayer"].frame.minY
      print("SEARCH_COVER_HIT frame=\(cover.frame) miniTop=\(miniTop) hittable=\(cover.isHittable)")
      if cover.isHittable && cover.frame.maxY < miniTop { break }
      let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.65))
      let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45))
      if cover.exists && cover.frame.minY < 170 {
        end.press(forDuration: 0.15, thenDragTo: start)
      } else {
        start.press(forDuration: 0.15, thenDragTo: end)
      }
    }
    guard cover.isHittable else {
      XCTFail("Reference cover not found in search")
      return
    }
    cover.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
    let action = app.descendants(matching: .any).matching(identifier: "Play next").firstMatch
    if !action.waitForExistence(timeout: 3) {
      print("SEARCH_OPTIONS_HIERARCHY " + app.debugDescription)
    }
    XCTAssertTrue(action.exists)
    let screenshot = XCTAttachment(screenshot: app.screenshot())
    screenshot.name = "Search song options"
    screenshot.lifetime = .keepAlways
    add(screenshot)
    let mini = app.otherElements["miniPlayer"]
    XCTAssertTrue(mini.staticTexts["The Weeknd"].exists)
    XCTAssertFalse(mini.staticTexts["Revelries"].exists)
    action.tap()
    XCTAssertTrue(action.waitForNonExistence(timeout: 5))
    XCTAssertTrue(mini.staticTexts["The Weeknd"].exists)
    XCTAssertFalse(mini.staticTexts["Revelries"].exists)
  }
  @MainActor
  func testExpandedSkipControlsChangeTracksAndKeepTheirTouchTargets() {
    let app = XCUIApplication()
    app.launchArguments = ["--ui-test-player", "--ui-test-transport-local", "-AppleLanguages", "(en)"]
    app.launch()

    let play = app.buttons["playerTransportToggle"]
    guard play.waitForExistence(timeout: 20) else {
      XCTFail("Transport missing")
      return
    }
    let previous = app.buttons["playerPrevious"]
    let next = app.buttons["playerNext"]
    let previousFrame = previous.frame
    let nextFrame = next.frame
    XCTAssertTrue(previous.isHittable)
    XCTAssertTrue(next.isHittable)
    XCTAssertGreaterThanOrEqual(previousFrame.width, 44)
    XCTAssertGreaterThanOrEqual(previousFrame.height, 44)
    XCTAssertEqual(previousFrame.width, nextFrame.width, accuracy: 0.01)
    XCTAssertEqual(previousFrame.height, nextFrame.height, accuracy: 0.01)
    if app.frame.width >= 420 && app.frame.width < 540 && app.frame.height > app.frame.width
      && app.frame.width / app.frame.height >= 0.65 {
      XCTAssertLessThan(play.frame.midX, app.frame.midX - 10)
      XCTAssertGreaterThan(play.frame.midX, app.frame.midX - 22)
    } else {
      XCTAssertEqual(play.frame.midX, app.frame.midX, accuracy: 1)
    }
    XCTAssertEqual(play.frame.midX - previousFrame.midX, nextFrame.midX - play.frame.midX, accuracy: 1)
    XCTAssertEqual(previousFrame.midY, play.frame.midY, accuracy: 1)
    XCTAssertEqual(nextFrame.midY, play.frame.midY, accuracy: 1)

    let title = app.staticTexts["playerSongTitle"].firstMatch
    func waitForTitle(_ text: String, timeout: TimeInterval = 5) -> Bool {
      XCTWaiter.wait(for: [XCTNSPredicateExpectation(
        predicate: NSPredicate(format: "exists == true AND label == %@", text), object: title
      )], timeout: timeout) == .completed
    }
    XCTAssertTrue(waitForTitle("First local track"))
    next.press(forDuration: 0.1)
    XCTAssertTrue(waitForTitle("Second local track"))
    if play.label == "Pause" { play.tap() }
    previous.tap()

    if title.label == "Second local track" {
      previous.tap()
    }
    XCTAssertTrue(waitForTitle("First local track"))
    XCTAssertEqual(previous.frame, previousFrame)
    XCTAssertEqual(next.frame, nextFrame)
    let capture = XCTAttachment(screenshot: app.screenshot())
    capture.name = "Expanded player after next and previous on local audio"
    capture.lifetime = .keepAlways
    add(capture)
  }
  @MainActor
  func testLyricsHandoverKeepsTheHeaderClearAndMovesTheNextPhraseUp() {
    let app = XCUIApplication()
    app.launchArguments = [
      "--ui-test-player", "--ui-test-lyrics", "--ui-test-position=72.082", "--ui-test-paused",
    ]
    app.launch()
    let header = app.buttons["Return to player"]
    guard header.waitForExistence(timeout: 15) else {
      XCTFail("Lyrics header missing: " + app.debugDescription)
      return
    }
    let first = app.otherElements["lyricRow-13"]
    let next = app.otherElements["lyricRow-14"]
    XCTAssertTrue(first.waitForExistence(timeout: 15))
    let settled = NSPredicate { _, _ in
      first.exists && first.frame.minY >= header.frame.maxY + 32
        && first.frame.minY < header.frame.maxY + 55
    }
    XCTAssertEqual(
      XCTWaiter.wait(for: [expectation(for: settled, evaluatedWith: app)], timeout: 12), .completed)
    XCTAssertTrue(next.exists)
    let nextBefore = next.frame.minY
    let play = app.buttons["playerTransportToggle"]
    XCTAssertTrue(
      play.waitForNonExistence(timeout: 8),
      "Lyrics controls should stand down after the idle interval")
    app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.85)).tap()
    let revealed = play.waitForExistence(timeout: 3)
    let revealShot = XCTAttachment(screenshot: app.screenshot())
    revealShot.name = "Lyrics controls reveal"
    revealShot.lifetime = .keepAlways
    add(revealShot)
    guard revealed else {
      XCTFail("Lyrics controls did not reappear")
      return
    }
    XCTAssertTrue(play.isHittable)
    play.tap()
    let moved = NSPredicate { _, _ in
      print("LYRIC_HANDOVER nextBefore=\(nextBefore) nextNow=\(next.frame) header=\(header.frame)")
      return next.exists && next.frame.minY < nextBefore - 30
        && next.frame.minY >= header.frame.maxY + 32
    }
    XCTAssertEqual(
      XCTWaiter.wait(for: [expectation(for: moved, evaluatedWith: app)], timeout: 10), .completed)
    let interlude = app.otherElements["lyricRow-16"]
    let interludeStarted = NSPredicate { _, _ in
      interlude.exists && interlude.value as? String == "Current lyric"
    }
    XCTAssertEqual(
      XCTWaiter.wait(for: [expectation(for: interludeStarted, evaluatedWith: app)], timeout: 20),
      .completed)
    let interludePlaced = NSPredicate { _, _ in
      print(
        "LYRIC_INTERLUDE frame=\(interlude.exists ? interlude.frame : .zero) value=\(interlude.value ?? "nil") header=\(header.frame)"
      )
      return interlude.exists && interlude.value as? String == "Current lyric"
        && interlude.frame.minY >= header.frame.maxY + 32
        && interlude.frame.minY < header.frame.maxY + 58
    }
    XCTAssertEqual(
      XCTWaiter.wait(for: [expectation(for: interludePlaced, evaluatedWith: app)], timeout: 3),
      .completed)
    RunLoop.current.run(until: Date().addingTimeInterval(1))
    let screenshot = XCTAttachment(screenshot: app.screenshot())
    screenshot.name = "Lyrics header and phrase handover"
    screenshot.lifetime = .keepAlways
    add(screenshot)
  }
  @MainActor
  func testSongDrawerDismissesBeforeReopeningAndKeepsTheRecording() {
    let app = XCUIApplication()
    app.launchArguments = ["--ui-test-player", "--ui-test-actions", "--ui-test-paused"]
    app.launch()
    let drawer = app.descendants(matching: .any).matching(identifier: "songOptionsDrawer")
      .firstMatch
    XCTAssertTrue(drawer.waitForExistence(timeout: 20))
    XCTAssertTrue(app.buttons["Play next"].firstMatch.waitForExistence(timeout: 5))
    app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.1)).tap()
    XCTAssertTrue(drawer.waitForNonExistence(timeout: 5))
    app.buttons["More"].firstMatch.tap()
    XCTAssertTrue(drawer.waitForExistence(timeout: 5))
    XCTAssertTrue(drawer.staticTexts["The Weeknd"].firstMatch.exists)
    let grip = app.descendants(matching: .any).matching(identifier: "songOptionsHandle").firstMatch
    XCTAssertTrue(grip.waitForExistence(timeout: 3))
    print("SONG_DRAWER_FRAME \(drawer.frame) HANDLE_FRAME \(grip.frame)")
    let handle = grip.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
    let restingY = grip.frame.minY
    handle.press(
      forDuration: 0.05,
      thenDragTo: handle.withOffset(CGVector(dx: 0, dy: 64)), withVelocity: .slow,
      thenHoldForDuration: 0)
    XCTAssertTrue(drawer.exists)
    let returnDeadline = Date().addingTimeInterval(3)
    while abs(grip.frame.minY - restingY) > 2 && Date() < returnDeadline {
      RunLoop.current.run(until: Date().addingTimeInterval(0.05))
    }
    XCTAssertEqual(grip.frame.minY, restingY, accuracy: 2)
    handle.press(
      forDuration: 0.05,
      thenDragTo: handle.withOffset(CGVector(dx: 0, dy: 230)), withVelocity: .slow,
      thenHoldForDuration: 0)
    XCTAssertTrue(drawer.waitForNonExistence(timeout: 5))
    XCTAssertTrue(app.staticTexts["The Weeknd"].firstMatch.exists)
  }

  @MainActor
  func testPlayerActionsOpenLyricsTimingWithoutChangingTrack() {
    let app = XCUIApplication()
    app.launchArguments = ["--ui-test-player", "--ui-test-actions", "--ui-test-paused", "-AppleLanguages", "(en)"]
    app.launch()
    let offset = app.buttons["Lyrics offset"].firstMatch
    XCTAssertTrue(offset.waitForExistence(timeout: 15))
    for _ in 0..<3 {
      if offset.isHittable { break }
      app.swipeUp()
    }
    offset.tap()
    let value = app.staticTexts["lyricsOffsetValue"]
    XCTAssertTrue(value.waitForExistence(timeout: 5))
    let screenshot = XCTAttachment(screenshot: app.screenshot())
    screenshot.name = "Player lyrics offset"
    screenshot.lifetime = .keepAlways
    add(screenshot)
    let before = value.label
    app.buttons["Increase lyrics offset"].tap()
    XCTAssertNotEqual(value.label, before)
    let slider = app.sliders["lyricsOffsetSlider"]
    slider.adjust(toNormalizedSliderPosition: 1)
    XCTAssertFalse(app.buttons["Increase lyrics offset"].isEnabled)
    XCTAssertTrue(app.buttons["Decrease lyrics offset"].isEnabled)
    slider.adjust(toNormalizedSliderPosition: 0)
    XCTAssertFalse(app.buttons["Decrease lyrics offset"].isEnabled)
    XCTAssertTrue(app.buttons["Increase lyrics offset"].isEnabled)
    app.buttons["Reset"].tap()
    XCTAssertEqual(value.label, before)
    app.buttons["Increase lyrics offset"].tap()
    let adjusted = value.label
    app.buttons["lyricsOffsetClose"].tap()
    XCTAssertTrue(value.waitForNonExistence(timeout: 5))
    XCTAssertTrue(app.staticTexts["The Weeknd"].firstMatch.exists)
    app.buttons["playerMore"].tap()
    app.buttons["Lyrics offset"].tap()
    XCTAssertTrue(value.waitForExistence(timeout: 5))
    XCTAssertEqual(value.label, adjusted)
    app.buttons["Reset"].tap()
    app.buttons["lyricsOffsetClose"].tap()
  }
  @MainActor
  func testAudioDrawerTogglesAnEffectWithoutChangingTheRecording() {
    let app = XCUIApplication()
    app.launchArguments = ["--ui-test-player", "--ui-test-effects", "--ui-test-paused"]
    app.launch()
    let tools = app.buttons["audioGroup-Tools"]
    XCTAssertTrue(tools.waitForExistence(timeout: 15))
    if !tools.isHittable { app.swipeUp() }
    tools.tap()
    let effect = app.switches["audioEffect-bass"]
    XCTAssertTrue(effect.waitForExistence(timeout: 5))
    let wasEnabled = effect.value as? String == "1"
    effect.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
    XCTAssertEqual(effect.value as? String, wasEnabled ? "0" : "1")
    if wasEnabled { effect.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap() }
    XCTAssertEqual(effect.value as? String, "1")
    app.navigationBars.buttons.element(boundBy: 0).tap()
    XCTAssertTrue(app.staticTexts["The Weeknd"].firstMatch.exists)
    XCTAssertTrue(app.buttons["audioReset"].waitForExistence(timeout: 5))
    app.buttons["audioReset"].tap()
    XCTAssertTrue(app.buttons["audioReset"].waitForNonExistence(timeout: 5))
    XCTAssertTrue(app.sliders["audioSpeed"].exists)
    XCTAssertTrue(app.sliders["audioPitch"].exists)
  }
  @MainActor
  func testLyricsProviderSheetCanSelectAnotherSource() {
    let app = XCUIApplication()
    app.launchArguments = [
      "--ui-test-player", "--ui-test-lyrics", "--ui-test-providers", "--ui-test-paused",
      "-AppleLanguages", "(en)",
    ]
    app.launch()
    let title = app.staticTexts["Choose lyrics provider"]
    guard title.waitForExistence(timeout: 15) else {
      XCTFail("Provider drawer missing")
      return
    }
    let row = app.buttons["lyricsProvider-LRCLIB"]
    for _ in 0..<4 {
      if row.isHittable { break }
      app.swipeUp()
    }
    XCTAssertTrue(row.isHittable)
    row.tap()
    XCTAssertTrue(title.waitForNonExistence(timeout: 10))
    app.buttons["playerMore"].tap()
    let provider = app.buttons["chooseLyricsProvider"]
    XCTAssertTrue(provider.waitForExistence(timeout: 3))
    XCTAssertTrue(provider.label.contains("LRCLIB"))
    provider.tap()
    XCTAssertTrue(title.waitForExistence(timeout: 5))
  }
  @MainActor
  func testPlayerClosesByDraggingAndReopensFromMiniPlayer() {
    let app = XCUIApplication()
    app.launchArguments = ["--ui-test-player", "--ui-test-paused"]
    app.launch()
    let close = app.buttons["Close player"]
    XCTAssertTrue(close.waitForExistence(timeout: 15))
    let animated = XCTNSPredicateExpectation(
      predicate: NSPredicate(format: "value == 'Animated artwork'"), object: close)
    XCTAssertEqual(XCTWaiter.wait(for: [animated], timeout: 25), .completed)
    let top = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2))
    let bottom = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.85))
    top.press(forDuration: 0.1, thenDragTo: bottom, withVelocity: .slow, thenHoldForDuration: 0.2)
    guard close.waitForNonExistence(timeout: 5) else {
      XCTFail("Dragging the artwork must close the player")
      return
    }
    let mini = app.otherElements["miniPlayer"].firstMatch
    guard mini.waitForExistence(timeout: 15) else {
      XCTFail("Mini-player missing after closing")
      return
    }
    XCTAssertEqual(mini.frame.height, 48, accuracy: 1)
    let toggle = app.buttons["miniTransportToggle"]
    XCTAssertTrue(toggle.waitForExistence(timeout: 15))
    XCTAssertEqual(toggle.frame.width, 40, accuracy: 1)
    XCTAssertEqual(toggle.frame.height, 40, accuracy: 1)
    toggle.tap()
    XCTAssertTrue(
      NSPredicate(format: "label == 'Pause'").evaluate(with: toggle)
        || XCTWaiter.wait(
          for: [
            XCTNSPredicateExpectation(
              predicate: NSPredicate(format: "label == 'Pause'"), object: toggle)
          ],
          timeout: 15) == .completed
    )
    XCTAssertFalse(close.exists, "The transport button must not also expand the mini-player")
    toggle.tap()
    XCTAssertFalse(close.exists)
    XCTAssertTrue(mini.staticTexts["The Weeknd"].exists)
    let screenshot = XCTAttachment(screenshot: app.screenshot())
    screenshot.name = "Native-sized mini-player"
    screenshot.lifetime = .keepAlways
    add(screenshot)
    let start = mini.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.5))
    start.press(forDuration: 0.1, thenDragTo: top)
    XCTAssertTrue(close.waitForExistence(timeout: 5))
    close.tap()
    XCTAssertTrue(close.waitForNonExistence(timeout: 5))
  }
  @MainActor
  func testPlayerTapPresentationAndCancelledDismissalKeepTheSearch() {
    let app = XCUIApplication()
    app.launchArguments = ["--ui-test-player", "--ui-test-music-library", "--ui-test-static-artwork",
      "--ui-test-search", "--ui-test-paused", "-AppleLanguages", "(en)"]
    app.launch()
    let close = app.buttons["Close player"]
    XCTAssertTrue(close.waitForExistence(timeout: 20))
    XCTAssertTrue(app.staticTexts["The Weeknd"].firstMatch.waitForExistence(timeout: 30))
    close.tap()
    XCTAssertTrue(close.waitForNonExistence(timeout: 5))
    app.tabBars.firstMatch.buttons["Search"].tap()
    let search = app.searchFields["Artists, songs, lyrics and more"]
    XCTAssertTrue(search.waitForExistence(timeout: 25))
    let query = "Blinding Lights The Weeknd"
    XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(
      predicate: NSPredicate(format: "value == %@", query), object: search)], timeout: 25), .completed)
    let mini = app.otherElements["miniPlayer"].firstMatch
    XCTAssertTrue(mini.waitForExistence(timeout: 5))
    mini.coordinate(withNormalizedOffset: CGVector(dx: 0.35, dy: 0.5)).tap()
    XCTAssertTrue(close.waitForExistence(timeout: 5))
    let opened = XCTAttachment(screenshot: app.screenshot())
    opened.name = "Player expanded from Search with still artwork"
    opened.lifetime = .keepAlways; add(opened)
    let top = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2))
    let partial = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.31))
    top.press(forDuration: 0.1, thenDragTo: partial, withVelocity: .slow, thenHoldForDuration: 0.5)
    XCTAssertTrue(close.exists, "A short, stopped drag must settle back into the open player")
    close.tap()
    XCTAssertTrue(close.waitForNonExistence(timeout: 5))
    XCTAssertEqual(search.value as? String, query)
    XCTAssertTrue(mini.staticTexts["The Weeknd"].exists)
  }

  @MainActor
  func testStreamingAlbumKeepsAnimatedArtworkDuringRepeatedSkips() {
    verifyAlbumArtworkDuringRepeatedSkips(downloaded: false)
  }

  @MainActor
  func testDownloadedAlbumKeepsAnimatedArtworkDuringRepeatedSkips() {
    verifyAlbumArtworkDuringRepeatedSkips(downloaded: true)
  }

  @MainActor
  private func verifyAlbumArtworkDuringRepeatedSkips(downloaded: Bool) {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = ["--ui-test-player", "--ui-test-local-library", "--ui-test-muted",
      "--ui-test-track-query=Bring Me To Life Evanescence", "--ui-test-track-artist=Evanescence",
      "--ui-test-album-track", "--ui-test-album-canvas-cycle", "-AppleLanguages", "(en)"]
    if downloaded { app.launchArguments.append("--ui-test-album-canvas-downloaded") }
    app.launch()
    let close = app.buttons["Close player"]
    XCTAssertTrue(close.waitForExistence(timeout: 20))
    let animated = NSPredicate(format: "value == 'Animated artwork'")
    XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: animated, object: close)],
      timeout: downloaded ? 105 : 35), .completed)
    let transport = app.buttons["playerTransportToggle"]
    let playing = NSPredicate(format: "enabled == true AND label == 'Pause'")
    XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: playing, object: transport)],
      timeout: 20), .completed)
    let title = app.descendants(matching: .any).matching(identifier: "playerSongTitle").firstMatch
    let next = app.buttons["playerNext"]
    XCTAssertTrue(title.exists)
    var visited = Set([title.label])
    for pass in 0..<6 {
      let before = title.label
      next.tap()
      XCTAssertNotEqual(title.label, before)
      XCTAssertTrue(animated.evaluate(with: close), "Animated artwork disappeared on skip \(pass + 1)")
      visited.insert(title.label)
    }
    XCTAssertEqual(visited.count, 4)
    XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: playing, object: transport)],
      timeout: 20), .completed)
    print("ALBUM_CANVAS_CYCLE source=\(downloaded ? "downloaded" : "streaming") bounds=\(app.frame) skips=6 titles=\(visited.count)")
    let capture = XCTAttachment(screenshot: app.screenshot())
    capture.name = downloaded ? "Downloaded album after six skips" : "Streaming album after six skips"
    capture.lifetime = .keepAlways
    add(capture)
  }

  @MainActor
  func testAnimatedArtworkSurvivesHeaderAndMiniPlayerRoundTrips() {
    let app = XCUIApplication()
    app.launchArguments = ["--ui-test-player", "--ui-test-music-library", "--ui-test-paused",
      "--ui-test-track-query=Bring Me To Life Evanescence", "--ui-test-track-artist=Evanescence",
      "-AppleLanguages", "(en)"]
    app.launch()
    let close = app.buttons["Close player"]
    XCTAssertTrue(close.waitForExistence(timeout: 25))
    func waitForMotion() {
      XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(
        predicate: NSPredicate(format: "value == 'Animated artwork'"), object: close)],
        timeout: 30), .completed)
    }
    waitForMotion()
    let expanded = XCTAttachment(screenshot: app.screenshot())
    expanded.name = "Animated album artwork before panel transition"
    expanded.lifetime = .keepAlways; add(expanded)
    let compactCover = app.buttons["Return to player"]
    for panel in ["playerLyrics", "playerQueue"] {
      app.buttons[panel].tap()
      XCTAssertTrue(compactCover.waitForExistence(timeout: 5))
      XCTAssertEqual(compactCover.frame.width, 72, accuracy: 1)
      XCTAssertEqual(app.buttons.matching(identifier: "playerMore").count, 1)
      compactCover.tap()
      XCTAssertTrue(compactCover.waitForNonExistence(timeout: 5))
      waitForMotion()
    }
    close.tap()
    XCTAssertTrue(close.waitForNonExistence(timeout: 5))
    XCTAssertFalse(app.buttons["playerTransportToggle"].exists)
    XCTAssertFalse(app.buttons["playerMore"].exists)
    XCTAssertFalse(app.sliders["Playback position"].exists)
    let mini = app.otherElements["miniPlayer"].firstMatch
    XCTAssertTrue(mini.waitForExistence(timeout: 5))
    XCTAssertTrue(mini.staticTexts["Evanescence"].exists)
    mini.coordinate(withNormalizedOffset: CGVector(dx: 0.35, dy: 0.5)).tap()
    XCTAssertTrue(close.waitForExistence(timeout: 5))
    waitForMotion()
    XCTAssertTrue(app.staticTexts["Evanescence"].firstMatch.exists)
    let reopened = XCTAttachment(screenshot: app.screenshot())
    reopened.name = "Animated album artwork retained after reopening"
    reopened.lifetime = .keepAlways; add(reopened)
  }

  @MainActor
  func testMiniPlayerReopensTheLastLyricsOrQueuePanel() {
    let app = XCUIApplication()
    app.launchArguments = ["--ui-test-player", "--ui-test-music-library", "--ui-test-static-artwork",
      "--ui-test-paused", "-AppleLanguages", "(en)"]
    app.launch()
    let close = app.buttons["Close player"]
    let lyrics = app.buttons["playerLyrics"]
    XCTAssertTrue(lyrics.waitForExistence(timeout: 25))
    lyrics.tap()
    XCTAssertTrue(app.scrollViews["lyricsViewport"].waitForExistence(timeout: 20))
    close.tap()
    XCTAssertTrue(close.waitForNonExistence(timeout: 5))
    let mini = app.otherElements["miniPlayer"].firstMatch
    XCTAssertTrue(mini.waitForExistence(timeout: 5))
    mini.coordinate(withNormalizedOffset: CGVector(dx: 0.35, dy: 0.5)).tap()
    XCTAssertTrue(close.waitForExistence(timeout: 5))
    XCTAssertTrue(app.scrollViews["lyricsViewport"].waitForExistence(timeout: 10))
    XCTAssertTrue(app.buttons["Return to player"].exists)
    app.buttons["playerQueue"].tap()
    XCTAssertTrue(app.scrollViews["lyricsViewport"].waitForNonExistence(timeout: 5))
    XCTAssertTrue(app.buttons["Return to player"].exists)
    close.tap()
    XCTAssertTrue(close.waitForNonExistence(timeout: 5))
    mini.coordinate(withNormalizedOffset: CGVector(dx: 0.35, dy: 0.5)).tap()
    XCTAssertTrue(close.waitForExistence(timeout: 5))
    XCTAssertTrue(app.buttons["Return to player"].exists)
    XCTAssertFalse(app.scrollViews["lyricsViewport"].exists)
    let capture = XCTAttachment(screenshot: app.screenshot())
    capture.name = "Queue restored directly after reopening mini-player"
    capture.lifetime = .keepAlways; add(capture)
  }

  @MainActor
  func testMiniPlayerRestoresLyricsAndQueueAfterTerminatingTheApp() {
    let app = XCUIApplication()
    let suite = "player-panel-ui-" + UUID().uuidString
    app.launchArguments = ["--ui-test-player", "--ui-test-music-library", "--ui-test-static-artwork",
      "--ui-test-paused", "--ui-test-player-panel-preferences=" + suite,
      "-AppleLanguages", "(en)"]
    app.launch()
    let close = app.buttons["Close player"]
    XCTAssertTrue(close.waitForExistence(timeout: 20))
    for panel in ["playerLyrics", "playerQueue"] {
      app.buttons[panel].tap()
      XCTAssertTrue(app.buttons["Return to player"].waitForExistence(timeout: 5))
      if panel == "playerLyrics" {
        XCTAssertTrue(app.scrollViews["lyricsViewport"].waitForExistence(timeout: 10))
      } else { XCTAssertTrue(app.scrollViews["lyricsViewport"].waitForNonExistence(timeout: 5)) }
      close.tap()
      XCTAssertTrue(close.waitForNonExistence(timeout: 5))
      app.terminate()
      app.launchArguments = ["--ui-test-mini-start", "--ui-test-music-library", "--ui-test-static-artwork",
        "--ui-test-paused", "--ui-test-player-panel-preferences=" + suite,
        "-AppleLanguages", "(en)"]
      app.launch()
      let mini = app.otherElements["miniPlayer"].firstMatch
      XCTAssertTrue(mini.waitForExistence(timeout: 15))
      XCTAssertFalse(close.exists)
      mini.coordinate(withNormalizedOffset: CGVector(dx: 0.35, dy: 0.5)).tap()
      XCTAssertTrue(close.waitForExistence(timeout: 5))
      XCTAssertTrue(app.buttons["Return to player"].waitForExistence(timeout: 5))
      if panel == "playerLyrics" {
        XCTAssertTrue(app.scrollViews["lyricsViewport"].waitForExistence(timeout: 10))
      } else { XCTAssertFalse(app.scrollViews["lyricsViewport"].exists) }
      app.buttons["Return to player"].tap()
      XCTAssertTrue(app.buttons["Return to player"].waitForNonExistence(timeout: 5))
    }
  }

  @MainActor
  func testARequestedSongFinishesLoadingAndStartsWhileTheAppIsInTheBackground() {
    let app = XCUIApplication()
    app.launchArguments = ["--ui-test-player", "--ui-test-music-library", "--ui-test-static-artwork",
      "--ui-test-background-preparation", "-AppleLanguages", "(en)"]
    app.launch()
    XCTAssertTrue(app.staticTexts["Background preparation track"].firstMatch.waitForExistence(timeout: 8))
    XCUIDevice.shared.press(.home)
    XCTAssertTrue(app.wait(for: .runningBackground, timeout: 5))
    let wait = XCTestExpectation(description: "Allow deliberately delayed playback to begin in background")
    XCTAssertEqual(XCTWaiter.wait(for: [wait], timeout: 18), .timedOut)
    app.activate()
    let toggle = app.buttons["playerTransportToggle"]
    XCTAssertTrue(toggle.waitForExistence(timeout: 3))
    XCTAssertEqual(toggle.label, "Pause")
    let slider = app.sliders["Playback position"]
    XCTAssertTrue(slider.waitForExistence(timeout: 3))
    let rawValue = slider.value
    print("BACKGROUND_PREPARATION sliderValue=\(String(describing: rawValue))")
    let text = (rawValue as? String ?? "").filter { $0.isNumber || $0 == "." || $0 == "," }
      .replacingOccurrences(of: ",", with: ".")
    let percentage = Double(text) ?? (rawValue as? NSNumber)?.doubleValue ?? -1
    let capture = XCTAttachment(screenshot: app.screenshot())
    capture.name = "Playback already advanced after returning from background"
    capture.lifetime = .keepAlways; add(capture)
    XCTAssertGreaterThan(percentage, 10,
      "Audio must already have advanced in the background, before returning to the app")
    toggle.tap()
  }

  @MainActor
  func testNativeSettingsAndSourceEditorSupportLightAndDarkAppearance() {
    let app = XCUIApplication()
    for appearance in ["light", "dark"] {
      app.launchArguments = ["--ui-test-local-library", "--ui-test-" + appearance,
        "-AppleLanguages", "(en)"]
      app.launch()
      let settings = app.descendants(matching: .any).matching(identifier: "accountSettings").firstMatch
      XCTAssertTrue(settings.waitForExistence(timeout: 10)); settings.tap()
      XCTAssertTrue(app.buttons["settings-sources"].waitForExistence(timeout: 5))
      func capture(_ title: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "Native settings " + appearance + " - " + title
        shot.lifetime = .keepAlways; add(shot)
      }
      capture("main")
      app.buttons["settings-sources"].tap()
      let addButton = app.buttons["addAudioSource"]
      XCTAssertTrue(addButton.waitForExistence(timeout: 5)); capture("sources")
      addButton.tap()
      XCTAssertTrue(app.textFields["audioSourceAddress"].waitForExistence(timeout: 5))
      XCTAssertFalse(app.buttons["saveAudioSource"].isEnabled)
      capture("source editor")
      app.buttons["Cancel"].tap()
      XCTAssertTrue(addButton.waitForExistence(timeout: 5))
      app.terminate()
    }
  }

  @MainActor
  func testRealYouTubeRecordingStartsInBackgroundAfterDelayedSelection() {
    let app = XCUIApplication()
    app.launchArguments = ["--ui-test-player", "--ui-test-music-library", "--ui-test-static-artwork",
      "--ui-test-background-preparation", "--ui-test-background-network", "-AppleLanguages", "(en)"]
    app.launch()
    XCTAssertTrue(app.staticTexts["Boyfriend"].firstMatch.waitForExistence(timeout: 8))
    XCUIDevice.shared.press(.home)
    XCTAssertTrue(app.wait(for: .runningBackground, timeout: 5))
    let wait = XCTestExpectation(description: "Wait for the native YouTube stream to start outside the app")
    XCTAssertEqual(XCTWaiter.wait(for: [wait], timeout: 18), .timedOut)
    app.activate()
    let toggle = app.buttons["playerTransportToggle"]
    XCTAssertTrue(toggle.waitForExistence(timeout: 3)); XCTAssertEqual(toggle.label, "Pause")
    let slider = app.sliders["Playback position"]
    XCTAssertTrue(slider.waitForExistence(timeout: 3))
    let text = (slider.value as? String ?? "").filter { $0.isNumber || $0 == "." || $0 == "," }
      .replacingOccurrences(of: ",", with: ".")
    let percent = Double(text) ?? -1
    print("BACKGROUND_YOUTUBE id=Ryg4YV4LmtY positionPercent=\(percent)")
    XCTAssertGreaterThan(percent, 2, "The actual YouTube recording must start and advance before foregrounding")
    let capture = XCTAttachment(screenshot: app.screenshot())
    capture.name = "Real YouTube playback already advanced after background loading"
    capture.lifetime = .keepAlways; add(capture)
    toggle.tap()
  }

  @MainActor
  @objc func testPlayerMenuContrast() {
    for appearance in ["light", "dark"] {
      let app = XCUIApplication()
      app.launchArguments = ["--ui-test-player", "--ui-test-paused", "--ui-test-" + appearance,
        "-AppleLanguages", "(en)"]
      app.launch()
      let more = app.buttons["playerMore"]
      XCTAssertTrue(more.waitForExistence(timeout: 15))
      more.tap()
      XCTAssertTrue(app.buttons["View Artist"].waitForExistence(timeout: 5))
      XCTAssertTrue(app.buttons["Add to queue"].exists)
      let capture = XCTAttachment(screenshot: app.screenshot())
      capture.name = "Player native menu contrast " + appearance
      capture.lifetime = .keepAlways
      add(capture)
      app.terminate()
    }
  }

  @MainActor
  func testStartingHomeAlbumDoesNotTrapTheNavigationUpdateCycle() {
    executionTimeAllowance = 60
    let app = XCUIApplication()
    app.launchArguments = ["--ui-test-browse-menu", "-AppleLanguages", "(en)"]
    app.launch()
    let card = app.buttons["browseCard-MPREb_YWjvGjCFaW6"]
    XCTAssertTrue(card.waitForExistence(timeout: 10))
    card.tap()
    let play = app.buttons.containing(.staticText, identifier: "Play").firstMatch
    XCTAssertTrue(play.waitForExistence(timeout: 20))
    play.tap()
    XCTAssertTrue(app.otherElements["miniPlayer"].firstMatch.waitForExistence(timeout: 5))
    app.tabBars.firstMatch.buttons["Library"].tap()
    let settings = app.descendants(matching: .any).matching(identifier: "accountSettings").firstMatch
    XCTAssertTrue(settings.waitForExistence(timeout: 5))
    settings.tap()
    XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5))
    app.buttons["Done"].tap()
    app.tabBars.firstMatch.buttons["Home"].tap()
    XCTAssertTrue(play.waitForExistence(timeout: 5))
    app.buttons["miniTransportToggle"].tap()
    print("HOME_ALBUM_FREEZE_UI playback-selected-and-navigation-responsive=true")
  }

  @MainActor
  func testRealTrackSelectionsDoNotFreezeSearchNavigationOrSettings() {
    let app = XCUIApplication()
    app.launchArguments = ["--ui-test-selection-freeze", "-AppleLanguages", "(en)"]
    app.launch()
    let tabs = app.tabBars.firstMatch
    tabs.buttons["Search"].tap()
    let field = app.searchFields["Artists, songs, lyrics and more"]
    XCTAssertTrue(field.waitForExistence(timeout: 5)); field.tap(); field.typeText("Playback audit\n")
    for id in ["Ryg4YV4LmtY", "hpTidiFWepc", "wU26xVT_vBU", "Ryg4YV4LmtY", "hpTidiFWepc", "wU26xVT_vBU"] {
      let row = app.buttons["searchSong-" + id]
      XCTAssertTrue(row.waitForExistence(timeout: 10)); row.tap()
      XCTAssertTrue(app.otherElements["miniPlayer"].firstMatch.waitForExistence(timeout: 5))
      let collapsed = tabs.buttons.matching(NSPredicate(format: "value == %@", "Collapsed")).firstMatch
      if !tabs.buttons["Library"].exists && collapsed.exists { collapsed.tap() }
      XCTAssertTrue(tabs.buttons["Library"].waitForExistence(timeout: 5))
      tabs.buttons["Library"].tap()
      let settings = app.descendants(matching: .any).matching(identifier: "accountSettings").firstMatch
      XCTAssertTrue(settings.waitForExistence(timeout: 5)); settings.tap()
      XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5))
      app.buttons["Done"].tap()
      tabs.buttons["Search"].tap()
      XCTAssertTrue(row.waitForExistence(timeout: 5))
      print("FREEZE_UI selected=\(id) settings-and-search-responsive=true")
    }
    app.buttons["miniTransportToggle"].tap()
  }

  @MainActor
  private func openLocalMusic(_ app: XCUIApplication) {
    let options = app.descendants(matching: .any).matching(identifier: "Library options").firstMatch
    XCTAssertTrue(options.waitForExistence(timeout: 10))
    options.tap()
    let local = app.buttons["Local Music"]
    XCTAssertTrue(local.waitForExistence(timeout: 5))
    local.tap()
  }

}
