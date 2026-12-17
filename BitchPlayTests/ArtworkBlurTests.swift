import UIKit
import XCTest

@testable import BitchPlay

final class ArtworkBlurTests: XCTestCase {
  @MainActor
  func testPlayerBackdropReactsToBassAndHighFrequenciesWithoutMovingItsEdges() throws {
    let sampleRate = 48_000
    func measure(_ frequency: Double) -> PlaybackBackdropAudioLevel {
      let meter = PlaybackBackdropMeter()
      meter.prepare(sampleRate: Double(sampleRate))
      meter.setEnabled(true)
      let samples = (0..<(sampleRate / 3)).map { frame in
        Int16(9_000 * sin(2 * .pi * frequency * Double(frame) / Double(sampleRate)))
      }
      samples.withUnsafeBufferPointer {
        meter.consume($0.baseAddress!, frames: $0.count, channels: 1)
      }
      let level = meter.level
      meter.setEnabled(false)
      XCTAssertEqual(meter.level, .silence)
      return level
    }
    let bass = measure(70)
    let treble = measure(1_700)
    XCTAssertGreaterThan(bass.bass, treble.bass * 3)
    XCTAssertGreaterThan(treble.detail, bass.detail)
    let image = try XCTUnwrap(UIImage(data: artworkData(size: 160, color: .purple)))
    let palette = try XCTUnwrap(PlayerBackdropPalette(image))
    let idle = palette.movingColors(at: 0)
    let reactive = palette.movingColors(at: 0, audio: bass)
    XCTAssertNotEqual(idle, reactive)
    let change = zip(idle, reactive).map { abs(PlayerBackdropPalette.luma($0) - PlayerBackdropPalette.luma($1)) }
    XCTAssertLessThanOrEqual(change.max() ?? 1, 0.026)
    let staticPoints = PlayerBackdropPalette.points(at: 0)
    let movingPoints = PlayerBackdropPalette.points(at: 0, audio: treble)
    XCTAssertNotEqual(staticPoints, movingPoints)
    XCTAssertEqual(staticPoints.first, movingPoints.first)
    XCTAssertEqual(staticPoints.last, movingPoints.last)
  }

  @MainActor
  func testCategoryArtworkPreparationKeepsTheMainActorResponsive() async throws {
    let source = try XCTUnwrap(UIImage(data: artworkData(size: 720, color: .purple)))
    let renderer = MoodArtworkRenderer()
    var gaps: [Double] = []
    let heartbeat = Task { @MainActor in
      var last = ContinuousClock.now
      while !Task.isCancelled {
        do { try await Task.sleep(for: .milliseconds(5)) } catch { return }
        let now = ContinuousClock.now
        let delta = last.duration(to: now).components
        gaps.append(Double(delta.seconds) * 1000 + Double(delta.attoseconds) / 1e15)
        last = now
      }
    }
    await Task.yield()
    for index in 0..<24 {
      let image = await renderer.duotone(source, rgb: index.isMultiple(of: 2) ? 0xCC6A55 : 0x8090C8)
      XCTAssertNotNil(image)
    }
    try await Task.sleep(for: .milliseconds(20))
    heartbeat.cancel(); await heartbeat.value
    print("CATEGORY_ARTWORK_PERF count=24 pixels=720 main_actor_max_gap_ms=\(gaps.max() ?? 0)")
    XCTAssertGreaterThan(gaps.count, 3)
    XCTAssertLessThan(gaps.max() ?? 1000, 100)
  }

  @MainActor
  func testCategoryArtworkKeepsItsPaletteAndAspectAtTheCardResolution() async throws {
    let format = UIGraphicsImageRendererFormat(); format.scale = 1
    let source = UIGraphicsImageRenderer(size: CGSize(width: 1600, height: 800), format: format).image { context in
      UIColor.black.setFill(); context.fill(CGRect(x: 0, y: 0, width: 800, height: 800))
      UIColor.white.setFill(); context.fill(CGRect(x: 800, y: 0, width: 800, height: 800))
    }
    let data = try XCTUnwrap(source.pngData())
    let store = ArtworkImageStore()
    let loaded = await store.image(for: URL(string: "https://example.test/category.png")!, pixels: 720, load: { _ in data })
    let prepared = try XCTUnwrap(loaded)
    let toned = await MoodArtworkRenderer.shared.duotone(prepared, rgb: 0xCC6A55)
    let result = try XCTUnwrap(toned?.cgImage)
    XCTAssertEqual(result.width, 720); XCTAssertEqual(result.height, 360)
    var bytes = [UInt8](repeating: 0, count: 8)
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    for (sample, x) in [0, result.width - 1].enumerated() {
      let pixel = try XCTUnwrap(result.cropping(to: CGRect(x: x, y: 100, width: 1, height: 1)))
      try bytes.withUnsafeMutableBytes { buffer in
        let context = try XCTUnwrap(CGContext(data: buffer.baseAddress!.advanced(by: sample * 4), width: 1, height: 1,
          bitsPerComponent: 8, bytesPerRow: 4, space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(pixel, in: CGRect(x: 0, y: 0, width: 1, height: 1))
      }
    }
    for (channel, base) in [204.0, 106.0, 85.0].enumerated() {
      XCTAssertEqual(Double(bytes[channel]), base * 0.32, accuracy: 2)
      XCTAssertEqual(Double(bytes[channel + 4]), base * 0.68 + 255 * 0.32, accuracy: 2)
    }
    XCTAssertEqual(bytes[3], 255); XCTAssertEqual(bytes[7], 255)
    let cancelled = Task {
      withUnsafeCurrentTask { $0?.cancel() }
      return await MoodArtworkRenderer.shared.duotone(prepared, rgb: 0)
    }
    let cancelledResult = await cancelled.value
    XCTAssertNil(cancelledResult)
  }

  @MainActor
  func testUnresizableImageURLsKeepSeparateRowAndPlayerResolutions() async throws {
    let store = ArtworkImageStore()
    let source = URL(string: "https://example.test/original-cover.jpg")!
    let data = artworkData(size: 1200, color: .red)
    let loader = ArtworkTestLoader(data: [source: data])
    async let row = store.image(for: source, pixels: 160, load: { try await loader.load($0) })
    async let player = store.image(for: source, pixels: 1200, load: { try await loader.load($0) })
    let images = await (row, player)
    XCTAssertEqual(images.0?.cgImage?.width, 160)
    XCTAssertEqual(images.1?.cgImage?.width, 1200)
    XCTAssertEqual(store.cached(for: source, pixels: 160)?.cgImage?.width, 160)
    XCTAssertEqual(store.cached(for: source, pixels: 1200)?.cgImage?.width, 1200)
    let apple = URL(string: "https://is1-ssl.mzstatic.com/image/thumb/album/1200x1200bb.jpg")!
    XCTAssertEqual(apple.artworkAt(160).absoluteString,
      "https://is1-ssl.mzstatic.com/image/thumb/album/160x160bb.jpg")
  }
  @MainActor
  func testAbandonedArtworkRequestsAreCancelledWhileSharedVisibleConsumersKeepLoading() async throws {
    let store = ArtworkImageStore()
    let source = URL(string: "https://example.test/cancellable.jpg")!
    let loader = CancellableArtworkLoader(data: artworkData(size: 160, color: .red))
    let first = Task { await store.image(for: source, pixels: 160, load: { try await loader.load($0) }) }
    let second = Task { await store.image(for: source, pixels: 160, load: { try await loader.load($0) }) }
    while await loader.started == 0 { await Task.yield() }
    first.cancel()
    let visible = await second.value
    let cancelled = await first.value
    XCTAssertNil(cancelled); XCTAssertNotNil(visible)
    let counts = await (loader.started, loader.cancelled)
    XCTAssertEqual(counts.0, 1); XCTAssertEqual(counts.1, 0)
    let abandoned = Task { await store.image(for: URL(string: "https://example.test/abandoned.jpg")!, pixels: 160,
      load: { try await loader.load($0) }) }
    while await loader.started < 2 { await Task.yield() }
    abandoned.cancel()
    let result = await abandoned.value
    let stopped = await loader.cancelled
    XCTAssertNil(result); XCTAssertEqual(stopped, 1)
  }
  @MainActor
  func testOpeningLargerArtworkKeepsTheCachedCoverAndNeverBorrowsAnotherRecording() async throws {
    let store = ArtworkImageStore()
    let source = try XCTUnwrap(URL(string: "https://yt3.googleusercontent.com/first=w120-h120-l90-rj"))
    let other = try XCTUnwrap(URL(string: "https://yt3.googleusercontent.com/second=w120-h120-l90-rj"))
    let small = artworkData(size: 160, color: .red)
    let large = artworkData(size: 720, color: .red)
    let loader = ArtworkTestLoader(data: [source.artworkAt(160): small, source.artworkAt(720): large])
    let image = await store.image(for: source, pixels: 160, load: { try await loader.load($0) })
    XCTAssertEqual(image?.cgImage?.width, 160)
    XCTAssertEqual(store.cached(for: source, pixels: 720)?.cgImage?.width, 160)
    XCTAssertNil(store.cached(for: other, pixels: 720))
    let upgraded = await store.image(for: source, pixels: 720, load: { try await loader.load($0) })
    XCTAssertEqual(upgraded?.cgImage?.width, 720)
    XCTAssertEqual(store.cached(for: source, pixels: 1200)?.cgImage?.width, 720)
    let smaller = await store.image(for: source, pixels: 480, load: { try await loader.load($0) })
    XCTAssertEqual(smaller?.cgImage?.width, 480)
    let requests = await loader.requests
    XCTAssertEqual(requests, [source.artworkAt(160), source.artworkAt(720)])
  }

  @MainActor
  func testArtworkRenditionFailureUsesTheOriginalAndAnUncachedFailureCanRetry() async throws {
    let store = ArtworkImageStore()
    let source = try XCTUnwrap(URL(string: "https://yt3.googleusercontent.com/fallback=w120-h120-l90-rj"))
    let loader = ArtworkTestLoader(data: [:])
    let missing = await store.image(for: source, pixels: 1200, load: { try await loader.load($0) })
    XCTAssertNil(missing)
    await loader.set(artworkData(size: 120, color: .blue), for: source)
    let fallback = await store.image(for: source, pixels: 1200, load: { try await loader.load($0) })
    XCTAssertEqual(fallback?.cgImage?.width, 120)
    XCTAssertNotNil(store.cached(for: source, pixels: 1200))
    let requests = await loader.requests
    XCTAssertEqual(requests, [source.artworkAt(1200), source, source.artworkAt(1200), source])
  }

  @MainActor
  func testSeveralVisibleCopiesShareTheSameArtworkRequest() async throws {
    let store = ArtworkImageStore()
    let source = try XCTUnwrap(URL(string: "https://example.org/shared-cover.jpg"))
    let loader = ArtworkTestLoader(data: [source: artworkData(size: 160, color: .red)])
    let images = await withTaskGroup(of: UIImage?.self) { group in
      for _ in 0..<8 {
        group.addTask { await store.image(for: source, pixels: 160, load: { try await loader.load($0) }) }
      }
      var images: [UIImage?] = []
      for await image in group { images.append(image) }
      return images
    }
    XCTAssertEqual(images.compactMap { $0 }.count, 8)
    let requests = await loader.requests
    XCTAssertEqual(requests, [source])
  }

  @MainActor
  private func artworkData(size: CGFloat, color: UIColor) -> Data {
    let format = UIGraphicsImageRendererFormat()
    format.scale = 1
    return UIGraphicsImageRenderer(size: CGSize(width: size, height: size), format: format)
      .pngData { context in color.setFill(); context.fill(CGRect(x: 0, y: 0, width: size, height: size)) }
  }

  func testArtworkSizeMatchesAndroidWithoutChangingTheRecording() throws {
    let cover = try XCTUnwrap(URL(string:
      "https://yt3.googleusercontent.com/recording=w120-h120-l90-rj"))
    for pixels in [160, 480, 544, 720, 1200] {
      XCTAssertEqual(cover.artworkAt(pixels).absoluteString,
        "https://yt3.googleusercontent.com/recording=w\(pixels)-h\(pixels)-l90-rj")
      XCTAssertEqual(cover.artworkAt(pixels).artworkAt(pixels), cover.artworkAt(pixels))
    }
    for source in [
      "https://i.ytimg.com/vi/exactVideo/hqdefault.jpg",
      "https://example.org/w120-h120.jpg",
      "https://yt3.googleusercontent.com.example.org/cover=w120-h120",
      "file:///music/cover.jpg",
      "https://yt3.googleusercontent.com/cover-without-hint",
    ] {
      let original = try XCTUnwrap(URL(string: source))
      XCTAssertEqual(original.artworkAt(1200), original)
    }
  }
  func testPreparedBackdropPreservesAspectAndUniformColour() throws {
    let renderer = UIGraphicsImageRenderer(
      size: CGSize(width: 256, height: 512),
      format: {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return format
      }())
    let source = renderer.image { context in
      UIColor(red: 0.8, green: 0.2, blue: 0.4, alpha: 1).setFill()
      context.fill(CGRect(x: 0, y: 0, width: 256, height: 512))
    }
    let result = try XCTUnwrap(ArtworkBlur.render(source)?.cgImage)
    XCTAssertEqual(result.width, 64)
    XCTAssertEqual(result.height, 128)
    let data = try XCTUnwrap(result.dataProvider?.data) as Data
    for index in stride(from: 0, to: data.count, by: 4) {
      XCTAssertEqual(Int(data[index]), 204, accuracy: 1)
      XCTAssertEqual(Int(data[index + 1]), 51, accuracy: 1)
      XCTAssertEqual(Int(data[index + 2]), 102, accuracy: 1)
      XCTAssertEqual(data[index + 3], 255)
    }
  }
  func testPreparedBackdropSpreadsArtworkEdgeWithoutChangingItsOrientation() throws {
    let format = UIGraphicsImageRendererFormat()
    format.scale = 1
    let source = UIGraphicsImageRenderer(size: CGSize(width: 128, height: 128), format: format)
      .image { c in
        UIColor.red.setFill()
        c.fill(CGRect(x: 0, y: 0, width: 64, height: 128))
        UIColor.blue.setFill()
        c.fill(CGRect(x: 64, y: 0, width: 64, height: 128))
      }
    let result = try XCTUnwrap(ArtworkBlur.render(source)?.cgImage)
    let data = try XCTUnwrap(result.dataProvider?.data) as Data
    func channel(_ x: Int, _ channel: Int) -> Int { Int(data[(64 * 128 + x) * 4 + channel]) }
    XCTAssertGreaterThan(channel(0, 0), 240)
    XCTAssertGreaterThan(channel(127, 2), 240)
    XCTAssertGreaterThan(channel(60, 2), 50)
    XCTAssertGreaterThan(channel(68, 0), 50)
  }

  func testNativePlayerBackgroundDiffusesHighContrastSleevesWithoutHardEdges() throws {
    let format = UIGraphicsImageRendererFormat()
    format.scale = 1
    let sleeve = UIGraphicsImageRenderer(size: CGSize(width: 120, height: 120), format: format)
      .image { context in
        UIColor.white.setFill(); context.fill(CGRect(x: 0, y: 0, width: 120, height: 120))
        UIColor.black.setFill(); context.fill(CGRect(x: 0, y: 0, width: 60, height: 120))
      }
    let palette = try XCTUnwrap(PlayerBackdropPalette(sleeve))
    let upper = palette.colors.prefix(6).map(PlayerBackdropPalette.luma)
    XCTAssertLessThan(try XCTUnwrap(upper.max()) - XCTUnwrap(upper.min()), 0.08)
    for color in palette.colors {
      XCTAssertEqual(color.x, color.y, accuracy: 0.005)
      XCTAssertEqual(color.y, color.z, accuracy: 0.005)
    }
    let image = try XCTUnwrap(palette.fallback.cgImage)
    let bytes = try XCTUnwrap(image.dataProvider?.data) as Data
    var largestStep = 0
    for y in 0..<image.height {
      for x in 0..<image.width {
        let offset = y * image.bytesPerRow + x * 4
        XCTAssertEqual(bytes[offset + 3], 255)
        if x > 0 { largestStep = max(largestStep, abs(Int(bytes[offset]) - Int(bytes[offset - 4]))) }
        if y > 0 {
          largestStep = max(largestStep, abs(Int(bytes[offset]) - Int(bytes[offset - image.bytesPerRow])))
        }
      }
    }
    XCTAssertLessThan(largestStep, 5, "The background must not retain a hard sleeve boundary")
  }

  func testSyntheticSleevesKeepTheUpperPlayerReadableAndTheBottomDark() throws {
    let format = UIGraphicsImageRendererFormat()
    format.scale = 1
    format.opaque = true
    let renderer = UIGraphicsImageRenderer(size: CGSize(width: 24, height: 24), format: format)
    for (name, base, upperRange, lowerRange) in [
      ("neutral", UIColor(white: 0.72, alpha: 1), 0.47...0.60, 0.30...0.45),
      ("blue", UIColor(red: 0.20, green: 0.40, blue: 0.65, alpha: 1), 0.32...0.46, 0.06...0.20)
    ] {
      let sleeve = renderer.image { context in
        base.setFill()
        context.fill(CGRect(x: 0, y: 0, width: 24, height: 24))
        UIColor.white.withAlphaComponent(0.10).setFill()
        context.fill(CGRect(x: 4, y: 4, width: 16, height: 16))
      }
      let palette = try XCTUnwrap(PlayerBackdropPalette(sleeve))
      for color in palette.colors.prefix(PlayerBackdropPalette.columns) {
        XCTAssertTrue(upperRange.contains(PlayerBackdropPalette.luma(color)), "\(name): \(color)")
      }
      for color in palette.colors.suffix(PlayerBackdropPalette.columns) {
        XCTAssertTrue(lowerRange.contains(PlayerBackdropPalette.luma(color)), "\(name): \(color)")
      }
      if name == "blue" {
        XCTAssertTrue(palette.colors.allSatisfy { $0.z > $0.x }, "Keep the blue sleeve's colour")
      }
      var minimum = 1.0, maximum = 0.0
      var previous = palette.movingColors(at: 0)
      for frame in 1...(120 * 28) {
        let next = palette.movingColors(at: Double(frame) / 120)
        for index in next.indices {
          let luma = PlayerBackdropPalette.luma(next[index])
          XCTAssertLessThan(abs(luma - PlayerBackdropPalette.luma(previous[index])), 0.001)
          XCTAssertTrue(next[index].x.isFinite && next[index].y.isFinite && next[index].z.isFinite)
        }
        let upper = PlayerBackdropPalette.luma(next[0])
        minimum = min(minimum, upper); maximum = max(maximum, upper)
        previous = next
      }
      XCTAssertGreaterThan(maximum - minimum, 0.04, "The colour field must move, rather than remain a static wash")
      XCTAssertLessThan(maximum - minimum, 0.26, "The background must not pulse aggressively")
      let attachment = XCTAttachment(image: palette.fallback)
      attachment.name = "\(name) native player colour field"
      attachment.lifetime = .keepAlways; add(attachment)
    }
  }

  func testDarkChromaticPlayerBackgroundPreservesTrinityReferenceLuminance() throws {
    let artwork = UIGraphicsImageRenderer(size: CGSize(width: 24, height: 24)).image { context in
      UIColor(red: 13 / 255, green: 39 / 255, blue: 22 / 255, alpha: 1).setFill()
      context.fill(CGRect(x: 0, y: 0, width: 24, height: 24))
    }
    let palette = try XCTUnwrap(PlayerBackdropPalette(artwork))
    for color in palette.colors.prefix(PlayerBackdropPalette.columns) {
      XCTAssertEqual(PlayerBackdropPalette.luma(color), 0.134, accuracy: 0.02)
      XCTAssertGreaterThan(color.y, color.z)
      XCTAssertGreaterThan(color.z, color.x)
    }
  }

  func testNearlyGraySleeveKeepsSeparateGreenAndVioletAccentsInMotion() throws {
    let format = UIGraphicsImageRendererFormat(); format.scale = 1
    let size = CGSize(width: 96, height: 96)
    let artwork = UIGraphicsImageRenderer(size: size, format: format).image { context in
      UIColor(white: 0.32, alpha: 1).setFill()
      context.fill(CGRect(origin: .zero, size: size))
      UIColor(red: 0.35, green: 0.60, blue: 0.30, alpha: 1).setFill()
      context.fill(CGRect(x: 26, y: 24, width: 10, height: 30))
      UIColor(red: 0.58, green: 0.24, blue: 0.56, alpha: 1).setFill()
      context.fill(CGRect(x: 50, y: 70, width: 25, height: 12))
    }
    let palette = try XCTUnwrap(PlayerBackdropPalette(artwork))
    func green(_ color: SIMD3<Double>) -> Double { color.y - max(color.x, color.z) }
    func violet(_ color: SIMD3<Double>) -> Double { min(color.x, color.z) - color.y }
    let start = palette.movingColors(at: 0)
    let halfTurn = palette.movingColors(at: 12.5)
    for field in [start, halfTurn] {
      XCTAssertGreaterThan(try XCTUnwrap(field.map(green).max()), 0.035)
      XCTAssertGreaterThan(try XCTUnwrap(field.map(violet).max()), 0.04)
      XCTAssertLessThan(try XCTUnwrap(field.map(PlayerBackdropPalette.luma).max()), 0.26)
    }
    let initialGreen = start.indices.max { green(start[$0]) < green(start[$1]) }
    let movedGreen = halfTurn.indices.max { green(halfTurn[$0]) < green(halfTurn[$1]) }
    XCTAssertNotEqual(initialGreen, movedGreen)
  }

  func testDarkWarmSleeveKeepsTheMeasuredPlayerShadowFloor() throws {
    let artwork = UIGraphicsImageRenderer(size: CGSize(width: 24, height: 24)).image { context in
      UIColor(red: 52 / 255, green: 32 / 255, blue: 20 / 255, alpha: 1).setFill()
      context.fill(CGRect(x: 0, y: 0, width: 24, height: 24))
    }
    let palette = try XCTUnwrap(PlayerBackdropPalette(artwork))
    let upper = palette.colors[0]
    let shadow = palette.colors[3 * PlayerBackdropPalette.columns]
    let lower = palette.colors[palette.colors.count - PlayerBackdropPalette.columns]
    XCTAssertTrue((0.174...0.196).contains(PlayerBackdropPalette.luma(upper)))
    XCTAssertTrue((0.105...0.132).contains(PlayerBackdropPalette.luma(shadow)))
    XCTAssertTrue((0.075...0.094).contains(PlayerBackdropPalette.luma(lower)))
    XCTAssertLessThan(shadow.x - shadow.z, 0.085)
    XCTAssertLessThan(lower.x - lower.z, 0.045)
    XCTAssertGreaterThan(upper.x, upper.y)
    XCTAssertGreaterThan(lower.y, lower.z)
  }

  func testMovingBackgroundNeverFoldsOrUncoversAnEdge() {
    for frame in 0..<(120 * 64) {
      let points = PlayerBackdropPalette.points(at: Double(frame) / 120)
      let next = PlayerBackdropPalette.points(at: Double(frame + 1) / 120)
      let columns = PlayerBackdropPalette.columns
      let rows = PlayerBackdropPalette.rows.count
      XCTAssertEqual(points.count, columns * rows)
      for row in 0..<rows {
        XCTAssertEqual(points[row * columns].x, 0)
        XCTAssertEqual(points[(row + 1) * columns - 1].x, 1)
        for column in 0..<(columns - 1) {
          XCTAssertLessThan(points[row * columns + column].x, points[row * columns + column + 1].x)
        }
      }
      for column in 0..<columns {
        XCTAssertEqual(points[column].y, 0)
        XCTAssertEqual(points[(rows - 1) * columns + column].y, 1)
        for row in 0..<(rows - 1) {
          XCTAssertLessThan(points[row * columns + column].y, points[(row + 1) * columns + column].y)
        }
      }
      for index in points.indices {
        XCTAssertLessThan(abs(next[index].x - points[index].x), 0.001)
        XCTAssertLessThan(abs(next[index].y - points[index].y), 0.001)
      }
    }
  }

  func testBackgroundClockStopsOffscreenAndResumesWithoutSkippingAhead() {
    var clock = PlayerBackdropClock()
    let start = Date(timeIntervalSinceReferenceDate: 1_000)
    clock.setRunning(true, at: start)
    XCTAssertEqual(clock.time(at: start.addingTimeInterval(3)), 3)
    clock.setRunning(false, at: start.addingTimeInterval(3))
    XCTAssertEqual(clock.time(at: start.addingTimeInterval(103)), 3)
    clock.setRunning(false, at: start.addingTimeInterval(103))
    clock.setRunning(true, at: start.addingTimeInterval(203))
    clock.setRunning(true, at: start.addingTimeInterval(204))
    XCTAssertEqual(clock.time(at: start.addingTimeInterval(205)), 5)
  }
}

private actor ArtworkTestLoader {
  var data: [URL: Data]
  private(set) var requests: [URL] = []
  init(data: [URL: Data]) { self.data = data }
  func set(_ bytes: Data, for url: URL) { data[url] = bytes }
  func load(_ url: URL) async throws -> Data {
    requests.append(url)
    try await Task.sleep(for: .milliseconds(25))
    guard let bytes = data[url] else { throw URLError(.fileDoesNotExist) }
    return bytes
  }
}

private actor CancellableArtworkLoader {
  let data: Data
  var started = 0
  var cancelled = 0
  init(data: Data) { self.data = data }
  func load(_ url: URL) async throws -> Data {
    started += 1
    do { try await Task.sleep(for: .milliseconds(150)) }
    catch { cancelled += 1; throw error }
    return data
  }
}
