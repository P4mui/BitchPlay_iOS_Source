import XCTest
import SwiftUI
import UIKit
@testable import BitchPlay

final class ArtistArtworkTests: XCTestCase {
  func testWideArtistHeroUsesAvailableSpaceWithoutChangingPhoneSizing() {
    XCTAssertGreaterThan(ArtistHeroLayout.height(in: CGSize(width: 1180, height: 760),
      wideDisplay: true, expansive: true), 600)
    XCTAssertLessThan(ArtistHeroLayout.height(in: CGSize(width: 820, height: 1180),
      wideDisplay: true, expansive: false), 810)
    XCTAssertEqual(ArtistHeroLayout.height(in: CGSize(width: 390, height: 760),
      wideDisplay: false, expansive: false), 471.9, accuracy: 0.01)
  }

  func testArtistBodyColorsKeepWhiteTitlesVisibleOnBrightArtwork() {
    XCTAssertEqual(ArtistPageTone.background("ffffff"), 0x595959)
    XCTAssertEqual(ArtistPageTone.background("efebf2"), 0x635f66)
    XCTAssertEqual(ArtistPageTone.background("251b14"), 0x251b14)
    XCTAssertEqual(ArtistPageTone.background("020509"), 0x020509)
    XCTAssertNil(ArtistPageTone.background("bad"))
    XCTAssertNil(ArtistPageTone.background(nil))
  }
  func testAnimatedReleaseKeepsItsLightToneAndDarkForegroundInsteadOfForcingDarkMode() throws {
    for (color, expectedScheme) in [(UIColor(red: 0.88, green: 0.86, blue: 0.78, alpha: 1), ColorScheme.light),
      (UIColor(red: 0.12, green: 0.05, blue: 0.03, alpha: 1), ColorScheme.dark)] {
      let image = UIGraphicsImageRenderer(size: CGSize(width: 64, height: 64)).image { context in
        color.setFill(); context.fill(CGRect(x: 0, y: 0, width: 64, height: 64))
      }
      let tone = try XCTUnwrap(ReleaseArtworkTone.sample(image))
      XCTAssertEqual(tone.lightScheme, expectedScheme)
      var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
      color.getRed(&red, green: &green, blue: &blue, alpha: &alpha)
      XCTAssertEqual(tone.red, Double(red), accuracy: 0.01)
      XCTAssertEqual(tone.green, Double(green), accuracy: 0.01)
      XCTAssertEqual(tone.blue, Double(blue), accuracy: 0.01)
    }
  }
  @MainActor
  func testBrightArtistPageActuallyRendersTheReferenceGrayInLightAndDarkMode() throws {
    let state = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let app = AppModel(stateURL: state, scrobblePreferences: nil, sessionIsSignedIn: { false })
    let player = PlayerModel(scrobblePreferences: nil, hapticsPreferences: nil, soundPreferences: nil)
    defer { player.stop(); try? FileManager.default.removeItem(at: state) }
    app.settings.reduceAnimation = true
    let page = DetailPage(browseId: "UC-bright-reference", title: "Jive Me", subtitle: "", kind: .artist,
      songs: [Song(videoId: "color-one", title: "120 BPM", artist: "Jive Me"),
        Song(videoId: "color-two", title: "IL ME DIT", artist: "Jive Me")], sections: [])
    let artwork = ArtistArtwork(artistID: "1457206983", name: "Jive Me",
      pageURL: URL(string: "https://music.apple.com/us/artist/jive-me/1457206983")!,
      stillURL: nil, logoURL: nil, logoAspectRatio: nil, videoURL: nil, backgroundHex: "ffffff")
    let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene)
    let previousKey = scene.windows.first { $0.isKeyWindow }
    let window = UIWindow(windowScene: scene)
    window.frame = scene.screen.bounds
    defer { window.isHidden = true; previousKey?.makeKey() }
    for scheme in [ColorScheme.light, .dark] {
      let root = NavigationStack {
        CatalogueArtistView(page: page, wash: .white, artworkRequest: { _ in artwork })
      }.environment(app).environment(player).preferredColorScheme(scheme)
      let host = UIHostingController(rootView: root)
      window.rootViewController = host
      window.overrideUserInterfaceStyle = scheme == .light ? .light : .dark
      window.makeKeyAndVisible()
      host.view.frame = window.bounds; host.view.layoutIfNeeded()
      RunLoop.current.run(until: Date().addingTimeInterval(1))
      let format = UIGraphicsImageRendererFormat(); format.scale = 1
      let image = UIGraphicsImageRenderer(size: window.bounds.size, format: format).image { _ in
        window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
      }
      let cg = try XCTUnwrap(image.cgImage)
      var bytes = [UInt8](repeating: 0, count: cg.width * cg.height * 4)
      bytes.withUnsafeMutableBytes { data in
        let context = CGContext(data: data.baseAddress, width: cg.width, height: cg.height,
          bitsPerComponent: 8, bytesPerRow: cg.width * 4, space: CGColorSpaceCreateDeviceRGB(),
          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.draw(cg, in: CGRect(x: 0, y: 0, width: cg.width, height: cg.height))
      }
      let offset = ((cg.height - 160) * cg.width + 3) * 4
      for channel in 0..<3 { XCTAssertEqual(Int(bytes[offset + channel]), 89, accuracy: 2) }
      let attachment = XCTAttachment(image: image)
      attachment.name = "Bright artist readable body \(scheme)"
      attachment.lifetime = .keepAlways; add(attachment)
    }
  }
  private func html(id: String = "123", title: String = "colby!", motion: Bool = true, includeFullscreen: Bool = false) throws -> String {
    var header: [String: Any] = ["id": id, "title": title,
      "artwork": ["dictionary": ["url": "https://is1-ssl.mzstatic.com/art/{w}x{h}{c}.{f}", "bgColor": "251b14"]],
      "artistLogo": ["dictionary": ["url": "https://is1-ssl.mzstatic.com/logo/{w}x{h}{c}.{f}",
        "width": 3000, "height": 1000]]]
    if motion {
      header["videoArtwork"] = ["dictionary": ["motionArtistSquare1x1": [
        "video": "https://mvod.itunes.apple.com/artist.m3u8",
        "previewFrame": ["url": "https://is1-ssl.mzstatic.com/preview/{w}x{h}{c}.{f}", "bgColor": "251b14"]]]]
    }
    if motion {
      var wideVideos = ["motionArtistWide16x9": [
        "video": "https://mvod.itunes.apple.com/wide.m3u8",
        "previewFrame": ["url": "https://is1-ssl.mzstatic.com/wide/{w}x{h}{c}.{f}"]]] as [String: Any]
      if includeFullscreen {
        wideVideos["motionArtistFullscreen16x9"] = [
          "video": "https://mvod.itunes.apple.com/full.m3u8",
          "previewFrame": ["url": "https://is1-ssl.mzstatic.com/full/{w}x{h}{c}.{f}"]
        ]
      }
      header["wideVideoArtwork"] = ["dictionary": wideVideos]
    }
    let page: [String: Any] = ["sections": [
      ["itemKind": "artistDetailHeader", "items": [header]],
      ["itemKind": "artistFeaturedContentAndTracks", "items": [["tracks": [["title": "Hello"], ["title": "Monster"]]]]]]]
    let data = try JSONSerialization.data(withJSONObject: page)
    return "<html><script>not JSON</script><script type=\"application/json\">"
      + String(decoding: data, as: UTF8.self) + "</script></html>"
  }
  private func parse(_ source: String, id: String = "123", name: String = "colby!", songs: [String] = ["Hello", "Monster"]) -> ArtistArtwork? {
    ArtistArtworkRepository.parse(source, artistID: id, name: name,
      pageURL: URL(string: "https://music.apple.com/us/artist/colby/123")!, songTitles: songs)
  }
  func testAnimatedArtistKeepsItsOwnLogoPreviewAndVideo() throws {
    let artwork = try XCTUnwrap(parse(try html()))
    XCTAssertEqual(artwork.videoURL?.absoluteString, "https://mvod.itunes.apple.com/artist.m3u8")
    XCTAssertEqual(artwork.stillURL?.absoluteString, "https://is1-ssl.mzstatic.com/preview/1200x1200bb.png")
    XCTAssertEqual(artwork.logoURL?.absoluteString, "https://is1-ssl.mzstatic.com/logo/1200x400bb.png")
    XCTAssertEqual(artwork.wideStillURL?.absoluteString, "https://is1-ssl.mzstatic.com/wide/1600x900bb.png")
    XCTAssertEqual(artwork.wideVideoURL?.absoluteString, "https://mvod.itunes.apple.com/wide.m3u8")
    XCTAssertEqual(artwork.logoAspectRatio, 3)
    XCTAssertEqual(artwork.backgroundHex, "251b14")
  }
  func testExpansiveArtworkPrefersTheFullScreenVideoAndItsOwnPreview() throws {
    let html = try html(includeFullscreen: true)
    let artwork = try XCTUnwrap(parse(html))
    XCTAssertEqual(artwork.wideVideoURL?.lastPathComponent, "full.m3u8")
    XCTAssertEqual(artwork.wideStillURL?.absoluteString, "https://is1-ssl.mzstatic.com/full/1600x900bb.png")
  }

  func testNamesakesAndUnrelatedCataloguesCannotSupplyAnArtistVideo() throws {
    let source = try html()
    XCTAssertNil(parse(source, id: "456"))
    XCTAssertNil(parse(source, name: "Colby"))
    XCTAssertNil(parse(source, songs: ["Someone else's song"]))
    XCTAssertNil(parse(source, songs: ["Hello", "Unrelated"]))
    XCTAssertNil(parse(source, songs: []))
    XCTAssertNotEqual(ArtistArtworkRepository.identity("colby!"), ArtistArtworkRepository.identity("Colby"))
    XCTAssertEqual(ArtistArtworkRepository.identity(" Édith   Piaf "), ArtistArtworkRepository.identity("edith piaf"))
  }
  func testStaticArtistAndUntrustedURLsFallBackWithoutInventingMotion() throws {
    let artwork = try XCTUnwrap(parse(try html(motion: false)))
    XCTAssertNil(artwork.videoURL)
    XCTAssertEqual(artwork.stillURL?.absoluteString, "https://is1-ssl.mzstatic.com/art/1200x1200bb.png")
    let invalid = try html().replacingOccurrences(of: "mvod.itunes.apple.com", with: "itunes.apple.com.attacker.test")
    XCTAssertNil(parse(invalid)?.videoURL)
  }
  func testLookupChecksArtistIdentityAndReusesTheVerifiedResult() async throws {
    let source = Data(try html().utf8)
    let counter = ArtistArtworkRequestCounter()
    let repository = ArtistArtworkRepository(country: "us") { url in
      await counter.record(url)
      if url.host == "itunes.apple.com" {
        return Data(#"{"results":[{"artistName":"Colby","artistId":456,"artistLinkUrl":"https://music.apple.com/us/artist/colby/456"},{"artistName":"colby!","artistId":123,"artistLinkUrl":"https://music.apple.com/us/artist/colby/123?uo=4"}]}"#.utf8)
      }
      XCTAssertEqual(url.lastPathComponent, "123")
      return source
    }
    let page = DetailPage(browseId: "UC-colby", title: "colby!", subtitle: "", kind: .artist,
      songs: [Song(videoId: "one", title: "Hello", artist: "colby!"), Song(videoId: "two", title: "Monster", artist: "colby!")], sections: [])
    let first = await repository.artwork(for: page)
    let repeated = await repository.artwork(for: page)
    XCTAssertEqual(first?.artistID, "123")
    XCTAssertEqual(repeated, first)
    let count = await counter.count
    XCTAssertEqual(count, 2)
    var unrelated = page
    unrelated.songs = [Song(videoId: "unknown", title: "Unrelated Song", artist: page.title)]
    let resultWithDifferentTitles = await repository.artwork(for: unrelated)
    XCTAssertNil(resultWithDifferentTitles)
  }
  @MainActor
  func testArtistPageRecoversArtworkWithoutBeingReopened() async throws {
    let count = ArtistArtworkRequestCounter()
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("artist-recovery-" + UUID().uuidString)
    let app = AppModel(stateURL: url, scrobblePreferences: nil)
    let player = PlayerModel(scrobblePreferences: nil, hapticsPreferences: nil, soundPreferences: nil)
    let page = DetailPage(browseId: "UC-colby", title: "colby!", subtitle: "", kind: .artist,
      songs: [Song(videoId: "one", title: "Hello", artist: "colby!")], sections: [])
    let artistURL = try XCTUnwrap(URL(string: "https://music.apple.com/us/artist/colby/123"))
    let artwork = ArtistArtwork(artistID: "123", name: page.title, pageURL: artistURL, stillURL: nil,
      logoURL: nil, logoAspectRatio: nil, videoURL: nil, backgroundHex: "555555")
    func view(connected: Bool) -> some View {
      NavigationStack {
        CatalogueArtistView(page: page, wash: .black, artworkRequest: { _ in
          await count.record(artistURL)
          return artwork
        }, networkAvailable: { connected })
      }.environment(app).environment(player)
    }
    let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene)
    let previous = scene.windows.first { $0.isKeyWindow }
    let window = UIWindow(windowScene: scene)
    let host = UIHostingController(rootView: view(connected: false))
    window.rootViewController = host
    window.makeKeyAndVisible()
    defer {
      window.isHidden = true
      previous?.makeKey()
      try? FileManager.default.removeItem(at: url)
    }
    try await Task.sleep(for: .milliseconds(150))
    let offlineCount = await count.count
    XCTAssertEqual(offlineCount, 0)
    host.rootView = view(connected: true)
    for _ in 0..<100 {
      if await count.count > 0 { break }
      try await Task.sleep(for: .milliseconds(10))
    }
    let onlineCount = await count.count
    XCTAssertEqual(onlineCount, 1)
    host.rootView = view(connected: false)
    try await Task.sleep(for: .milliseconds(150))
    host.rootView = view(connected: true)
    try await Task.sleep(for: .milliseconds(150))
    let finalCount = await count.count
    XCTAssertEqual(finalCount, 1)
  }

  func testTransientFailureCanRecoverWhenTheArtistPageIsReopened() async throws {
    let source = Data(try html().utf8)
    let counter = ArtistArtworkRequestCounter()
    let repository = ArtistArtworkRepository(country: "us") { url in
      let index = await counter.record(url)
      if index == 1 { throw URLError(.notConnectedToInternet) }
      if url.host == "itunes.apple.com" {
        return Data(#"{"results":[{"artistName":"colby!","artistId":123,"artistLinkUrl":"https://music.apple.com/us/artist/colby/123"}]}"#.utf8)
      }
      return source
    }
    let page = DetailPage(browseId: "UC-colby", title: "colby!", subtitle: "", kind: .artist,
      songs: [Song(videoId: "one", title: "Hello", artist: "colby!"),
        Song(videoId: "two", title: "Monster", artist: "colby!")], sections: [])
    let offline = await repository.artwork(for: page)
    XCTAssertNil(offline)
    let recovered = await repository.artwork(for: page)
    XCTAssertEqual(recovered?.artistID, "123")
    let cached = await repository.artwork(for: page)
    XCTAssertEqual(cached, recovered)
    let count = await counter.count
    XCTAssertEqual(count, 3)
  }
}

private actor ArtistArtworkRequestCounter {
  private(set) var count = 0
  @discardableResult func record(_ url: URL) -> Int { count += 1; return count }
}
