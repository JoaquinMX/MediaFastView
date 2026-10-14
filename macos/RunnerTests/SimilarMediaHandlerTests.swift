import AVFoundation
import CoreGraphics
import CoreVideo
import FlutterMacOS
import Foundation
import ImageIO
import XCTest
import Vision

@testable import media_fast_view

private final class SimilarMediaFakeResource: SecurityScopedResource {
  init(path: String) {
    self.path = path
  }

  let path: String
  private(set) var startCount = 0
  private(set) var stopCount = 0

  func startAccessingSecurityScopedResource() -> Bool {
    startCount += 1
    return true
  }

  func stopAccessingSecurityScopedResource() {
    stopCount += 1
  }
}

final class SimilarMediaHandlerTests: XCTestCase {
  func testFeaturePrintArchiveRoundTripsAndClassificationIsSemantic() throws {
    let imageURL = try makeImageFixture()
    defer { try? FileManager.default.removeItem(at: imageURL) }
    let image = try XCTUnwrap(ThumbnailHandler.imageAtPath(imageURL.path))
    let featurePrint = try XCTUnwrap(
      try ThumbnailHandler.featurePrint(for: image)
    )
    let archive = try SimilarMediaHandler.archive(featurePrint: featurePrint)
    let decoded = try SimilarMediaHandler.unarchive(featurePrint: archive)
    var distance: Float = -1
    try decoded.computeDistance(&distance, to: featurePrint)

    XCTAssertEqual(distance, 0, accuracy: 0.0001)
    let labels = try SimilarMediaHandler.classifications(for: image)
    XCTAssertTrue(labels.values.allSatisfy { (0...1).contains($0) })
    XCTAssertTrue(labels.keys.allSatisfy { !$0.contains(imageURL.lastPathComponent) })
  }

  func testDescriptorComparisonReturnsBestPairAndDistance() throws {
    let imageURL = try makeImageFixture()
    defer { try? FileManager.default.removeItem(at: imageURL) }
    let otherImageURL = try makeImageFixture(red: 0.9, green: 0.05, blue: 0.05)
    defer { try? FileManager.default.removeItem(at: otherImageURL) }
    let image = try XCTUnwrap(ThumbnailHandler.imageAtPath(imageURL.path))
    let otherImage = try XCTUnwrap(
      ThumbnailHandler.imageAtPath(otherImageURL.path)
    )
    let featurePrint = try XCTUnwrap(
      try ThumbnailHandler.featurePrint(for: image)
    )
    let otherFeaturePrint = try XCTUnwrap(
      try ThumbnailHandler.featurePrint(for: otherImage)
    )
    let archive = try SimilarMediaHandler.archive(featurePrint: featurePrint)
    let otherArchive = try SimilarMediaHandler.archive(
      featurePrint: otherFeaturePrint
    )

    let match = try SimilarMediaHandler.bestDescriptorMatch(
      sources: [archive],
      candidates: [otherArchive, archive]
    )

    XCTAssertEqual(match["sourceIndex"] as? Int, 0)
    XCTAssertEqual(match["candidateIndex"] as? Int, 1)
    let distance = try XCTUnwrap(match["bestDistance"] as? Double)
    XCTAssertEqual(distance, 0, accuracy: 0.0001)
  }

  func testInvalidDescriptorReportsComparisonStageAndNativeDetails() {
    let completed = expectation(description: "invalid comparison completed")
    let handler = SimilarMediaHandler(
      accessRegistry: SecurityScopedAccessRegistry(logWarning: { _ in })
    )
    handler.handle(
      FlutterMethodCall(
        methodName: "compareVisualDescriptors",
        arguments: [
          "sourceDescriptors": [FlutterStandardTypedData(bytes: Data([1]))],
          "candidateDescriptors": [FlutterStandardTypedData(bytes: Data([2]))],
        ]
      )
    ) { response in
      guard let error = response as? FlutterError else {
        XCTFail("Expected FlutterError")
        completed.fulfill()
        return
      }
      XCTAssertEqual(error.code, "SIMILAR_MEDIA_FAILED")
      let details = error.details as? [String: Any]
      XCTAssertEqual(details?["stage"] as? String, "comparison")
      XCTAssertNotNil(details?["nativeErrorDomain"] as? String)
      XCTAssertNotNil(details?["nativeErrorCode"] as? Int)
      completed.fulfill()
    }
    wait(for: [completed], timeout: 2)
  }

  func testDescribeImageBalancesBookmarkAndReturnsWirePayload() throws {
    let imageURL = try makeImageFixture()
    defer { try? FileManager.default.removeItem(at: imageURL) }
    let resource = SimilarMediaFakeResource(path: imageURL.path)
    let registry = SecurityScopedAccessRegistry(
      resolver: { _ in resource },
      logWarning: { _ in }
    )
    let handler = SimilarMediaHandler(accessRegistry: registry)
    let bookmark = Data([42]).base64EncodedString()
    let completed = expectation(description: "image description completed")

    handler.handle(
      FlutterMethodCall(
        methodName: "describeMedia",
        arguments: [
          "requestId": "image-bookmark",
          "path": imageURL.path,
          "bookmarkData": bookmark,
          "mediaType": "image",
        ]
      )
    ) { response in
      guard let payload = response as? [String: Any] else {
        XCTFail("Expected descriptor payload, got \(String(describing: response))")
        completed.fulfill()
        return
      }
      XCTAssertEqual(payload["recipe"] as? String, SimilarMediaHandler.recipeIdentifier)
      let frames = payload["frames"] as? [[String: Any]]
      XCTAssertEqual(frames?.count, 1)
      XCTAssertTrue(frames?.first?["timestampMs"] is NSNull)
      XCTAssertNotNil(frames?.first?["visualDescriptor"] as? FlutterStandardTypedData)
      XCTAssertNotNil(frames?.first?["subjects"] as? [String: Double])
      completed.fulfill()
    }
    wait(for: [completed], timeout: 15)

    XCTAssertEqual(resource.startCount, 1)
    XCTAssertEqual(resource.stopCount, 1)
  }

  func testDescribeVideoReturnsDurationAndActualSampleTimestamps() throws {
    let videoURL = try makeVideoFixture(frameCount: 30)
    defer { try? FileManager.default.removeItem(at: videoURL) }
    let resource = SimilarMediaFakeResource(path: videoURL.path)
    let registry = SecurityScopedAccessRegistry(
      resolver: { _ in resource },
      logWarning: { _ in }
    )
    let handler = SimilarMediaHandler(accessRegistry: registry)
    let fullDescription = expectation(description: "video description completed")
    var fullPayload: [String: Any]?

    handler.handle(
      FlutterMethodCall(
        methodName: "describeMedia",
        arguments: [
          "requestId": "video-full",
          "path": videoURL.path,
          "bookmarkData": Data([7]).base64EncodedString(),
          "mediaType": "video",
        ]
      )
    ) { response in
      fullPayload = response as? [String: Any]
      fullDescription.fulfill()
    }
    wait(for: [fullDescription], timeout: 20)

    let duration = try XCTUnwrap(fullPayload?["durationMs"] as? Int)
    XCTAssertGreaterThan(duration, 0)
    let frames = try XCTUnwrap(fullPayload?["frames"] as? [[String: Any]])
    XCTAssertGreaterThan(frames.count, 1)
    XCTAssertLessThanOrEqual(frames.count, 12)
    let timestamps = try frames.map { frame -> Int in
      let timestamp = try XCTUnwrap(frame["timestampMs"] as? Int)
      XCTAssertGreaterThanOrEqual(timestamp, 0)
      XCTAssertLessThanOrEqual(timestamp, duration)
      XCTAssertNotNil(frame["visualDescriptor"] as? FlutterStandardTypedData)
      return timestamp
    }
    XCTAssertTrue(timestamps.contains { $0 > 0 })

    let singleDescription = expectation(description: "single video frame completed")
    var singlePayload: [String: Any]?
    handler.handle(
      FlutterMethodCall(
        methodName: "describeMedia",
        arguments: [
          "requestId": "video-single",
          "path": videoURL.path,
          "bookmarkData": Data([7]).base64EncodedString(),
          "mediaType": "video",
          "timestampMs": duration / 2,
        ]
      )
    ) { response in
      singlePayload = response as? [String: Any]
      singleDescription.fulfill()
    }
    wait(for: [singleDescription], timeout: 20)
    let singleFrames = try XCTUnwrap(singlePayload?["frames"] as? [[String: Any]])
    XCTAssertEqual(singleFrames.count, 1)
    XCTAssertNotNil(singleFrames[0]["timestampMs"] as? Int)
    XCTAssertEqual(resource.startCount, 2)
    XCTAssertEqual(resource.stopCount, 2)
  }

  func testExplicitVideoFramePreservesTimestampAndSceneDescriptor() throws {
    let frameRate: Int32 = 60
    let frameCount = 180
    let videoURL = try makeVideoFixture(
      frameCount: frameCount,
      frameRate: frameRate,
      keyFrameInterval: frameCount,
      distinctScenes: true
    )
    defer { try? FileManager.default.removeItem(at: videoURL) }
    let asset = AVURLAsset(url: videoURL)
    let handler = SimilarMediaHandler(
      accessRegistry: SecurityScopedAccessRegistry(logWarning: { _ in })
    )
    let durationSeconds = CMTimeGetSeconds(
      asset.duration
    )
    let durationMilliseconds = Int((durationSeconds * 1000).rounded())
    let requestedTimestamps = [367, 967, 1_467, 2_667, durationMilliseconds - 1]
    let framePeriodMilliseconds = 1000.0 / Double(frameRate)

    for (requestIndex, requestedTimestamp) in requestedTimestamps.enumerated() {
      let completed = expectation(
        description: "explicit video frame \(requestIndex) completed"
      )
      var response: Any?
      handler.handle(
        FlutterMethodCall(
          methodName: "describeMedia",
          arguments: [
            "requestId": "video-explicit-\(requestIndex)",
            "path": videoURL.path,
            "mediaType": "video",
            "timestampMs": requestedTimestamp,
          ]
        )
      ) { value in
        response = value
        completed.fulfill()
      }
      wait(for: [completed], timeout: 20)

      let payload = try XCTUnwrap(
        response as? [String: Any],
        "Expected an explicit-frame payload, got \(String(describing: response))"
      )
      XCTAssertEqual(
        payload["recipe"] as? String,
        SimilarMediaHandler.recipeIdentifier
      )
      let frame = try XCTUnwrap(
        (payload["frames"] as? [[String: Any]])?.first
      )
      let actualTimestamp = try XCTUnwrap(frame["timestampMs"] as? Int)
      XCTAssertLessThanOrEqual(
        abs(Double(actualTimestamp - requestedTimestamp)),
        framePeriodMilliseconds + 1,
        "request \(requestedTimestamp) returned \(actualTimestamp)"
      )

      let targetFrameIndex = min(
        max(
          Int((Double(requestedTimestamp) / 1000 * Double(frameRate)).rounded()),
          0
        ),
        frameCount - 1
      )
      let descriptorData = try XCTUnwrap(
        (frame["visualDescriptor"] as? FlutterStandardTypedData)?.data
      )
      let returnedDescriptor = try SimilarMediaHandler.unarchive(
        featurePrint: descriptorData
      )
      let expectedFrame = try decodeReferenceFrame(
        from: asset,
        at: CMTime(value: Int64(targetFrameIndex), timescale: frameRate)
      )
      let expectedDescriptor = try XCTUnwrap(
        try ThumbnailHandler.featurePrint(for: expectedFrame.image)
      )
      var expectedDistance: Float = 0
      try returnedDescriptor.computeDistance(
        &expectedDistance,
        to: expectedDescriptor
      )
      XCTAssertLessThan(
        expectedDistance,
        0.25,
        "descriptor did not match scene at frame \(targetFrameIndex)"
      )

      let previousSceneIndex = max(targetFrameIndex - 20, 0)
      let previousSceneFrame = try decodeReferenceFrame(
        from: asset,
        at: CMTime(value: Int64(previousSceneIndex), timescale: frameRate)
      )
      let previousSceneDescriptor = try XCTUnwrap(
        try ThumbnailHandler.featurePrint(for: previousSceneFrame.image)
      )
      var previousSceneDistance: Float = 0
      try returnedDescriptor.computeDistance(
        &previousSceneDistance,
        to: previousSceneDescriptor
      )
      XCTAssertLessThan(
        expectedDistance,
        previousSceneDistance,
        "descriptor matched the previous scene instead of the requested frame"
      )
    }
  }

  func testExplicitVideoFrameMatchesZeroToleranceReferenceNearSceneChangeAndLastFrame() throws {
    let frameRate: Int32 = 30
    let frameCount = 30
    let videoURL = try makeVideoFixture(
      frameCount: frameCount,
      frameRate: frameRate,
      keyFrameInterval: frameCount,
      distinctScenes: true
    )
    defer { try? FileManager.default.removeItem(at: videoURL) }

    let asset = AVURLAsset(url: videoURL)
    let handler = SimilarMediaHandler(
      accessRegistry: SecurityScopedAccessRegistry(logWarning: { _ in })
    )
    let requestedTimestamps = [667, 967]

    for (requestIndex, requestedTimestamp) in requestedTimestamps.enumerated() {
      let targetFrameIndex = min(
        max(
          Int((Double(requestedTimestamp) / 1000 * Double(frameRate)).rounded()),
          0
        ),
        frameCount - 1
      )
      let reference = try decodeReferenceFrame(
        from: asset,
        at: CMTime(value: Int64(targetFrameIndex), timescale: frameRate)
      )
      let referenceTimestamp = Int(
        (CMTimeGetSeconds(reference.actualTime) * 1000).rounded()
      )
      XCTAssertEqual(referenceTimestamp, requestedTimestamp)
      let referencePrint = try XCTUnwrap(
        try ThumbnailHandler.featurePrint(for: reference.image)
      )
      let referenceArchive = try SimilarMediaHandler.archive(
        featurePrint: referencePrint
      )

      let completed = expectation(
        description: "exact explicit video frame \(requestIndex) completed"
      )
      var response: Any?
      handler.handle(
        FlutterMethodCall(
          methodName: "describeMedia",
          arguments: [
            "requestId": "video-exact-\(requestIndex)",
            "path": videoURL.path,
            "mediaType": "video",
            "timestampMs": requestedTimestamp,
          ]
        )
      ) { value in
        response = value
        completed.fulfill()
      }
      wait(for: [completed], timeout: 20)

      let payload = try XCTUnwrap(
        response as? [String: Any],
        "Expected an exact-frame payload, got \(String(describing: response))"
      )
      let frame = try XCTUnwrap(
        (payload["frames"] as? [[String: Any]])?.first
      )
      let actualTimestamp = try XCTUnwrap(frame["timestampMs"] as? Int)
      XCTAssertEqual(actualTimestamp, referenceTimestamp)
      let descriptorData = try XCTUnwrap(
        (frame["visualDescriptor"] as? FlutterStandardTypedData)?.data
      )
      let match = try SimilarMediaHandler.bestDescriptorMatch(
        sources: [referenceArchive],
        candidates: [descriptorData]
      )
      XCTAssertEqual(match["sourceIndex"] as? Int, 0)
      XCTAssertEqual(match["candidateIndex"] as? Int, 0)
      let distance = try XCTUnwrap(match["bestDistance"] as? Double)
      XCTAssertLessThan(
        distance,
        0.25,
        "descriptor did not match the zero-tolerance frame at \(requestedTimestamp) ms"
      )
    }
  }

  func testMalformedTransportStreamReportsContainerGuidance() throws {
    let fixture = try XCTUnwrap(
      Bundle(for: SimilarMediaHandlerTests.self).url(
        forResource: "mpeg_transport_stream",
        withExtension: "mp4"
      )
    )
    let handler = SimilarMediaHandler(
      accessRegistry: SecurityScopedAccessRegistry(logWarning: { _ in })
    )
    let completed = expectation(description: "malformed video failed")
    handler.handle(
      FlutterMethodCall(
        methodName: "describeMedia",
        arguments: [
          "requestId": "malformed-transport",
          "path": fixture.path,
          "mediaType": "video",
        ]
      )
    ) { response in
      let error = response as? FlutterError
      XCTAssertEqual(error?.code, "SIMILAR_MEDIA_FAILED")
      let details = error?.details as? [String: Any]
      XCTAssertTrue(["opening", "decoding"].contains(details?["stage"] as? String))
      XCTAssertNotNil(details?["nativeErrorDomain"] as? String)
      XCTAssertNotNil(details?["nativeErrorCode"] as? Int)
      let diagnosis = details?["diagnosis"] as? String
      XCTAssertTrue(diagnosis?.localizedCaseInsensitiveContains("transport stream") == true)
      XCTAssertFalse(error?.message?.contains("(stage.rawValue)") == true)
      XCTAssertTrue(error?.message?.localizedCaseInsensitiveContains("decoding") == true ||
        error?.message?.localizedCaseInsensitiveContains("opening") == true)
      completed.fulfill()
    }
    wait(for: [completed], timeout: 15)
  }

  func testCancellationBeforeDescribeReturnsCancelledWithoutOpeningMedia() {
    let handler = SimilarMediaHandler(
      accessRegistry: SecurityScopedAccessRegistry(logWarning: { _ in })
    )
    let cancelled = expectation(description: "cancelled descriptor")
    handler.handle(
      FlutterMethodCall(
        methodName: "cancelSimilarMedia",
        arguments: ["requestId": "cancel-before-start"]
      )
    ) { response in
      XCTAssertNil(response)
      handler.handle(
        FlutterMethodCall(
          methodName: "describeMedia",
          arguments: [
            "requestId": "cancel-before-start",
            "path": "/missing/image.png",
            "mediaType": "image",
          ]
        )
      ) { response in
        XCTAssertEqual((response as? FlutterError)?.code, "CANCELLED")
        cancelled.fulfill()
      }
    }
    wait(for: [cancelled], timeout: 2)
  }

  private func makeImageFixture(
    red: CGFloat = 0.1,
    green: CGFloat = 0.6,
    blue: CGFloat = 0.25
  ) throws -> URL {
    let width = 96
    let height = 72
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    let context = try XCTUnwrap(
      CGContext(
        data: nil,
        width: width,
        height: height,
        bitsPerComponent: 8,
        bytesPerRow: width * 4,
        space: colorSpace,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
      )
    )
    context.setFillColor(red: red, green: green, blue: blue, alpha: 1)
    context.fill(CGRect(x: 0, y: 0, width: width, height: height))
    let image = try XCTUnwrap(context.makeImage())
    let url = FileManager.default.temporaryDirectory
      .appendingPathComponent(UUID().uuidString)
      .appendingPathExtension("png")
    guard let destination = CGImageDestinationCreateWithURL(
      url as CFURL,
      "public.png" as CFString,
      1,
      nil
    ) else {
      throw NSError(domain: "SimilarMediaHandlerTests", code: 1)
    }
    CGImageDestinationAddImage(destination, image, nil)
    guard CGImageDestinationFinalize(destination) else {
      throw NSError(domain: "SimilarMediaHandlerTests", code: 2)
    }
    return url
  }

  private func makeVideoFixture(
    frameCount: Int,
    frameRate: Int32 = 30,
    keyFrameInterval: Int? = nil,
    distinctScenes: Bool = false
  ) throws -> URL {
    let url = FileManager.default.temporaryDirectory
      .appendingPathComponent(UUID().uuidString)
      .appendingPathExtension("mov")
    let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
    let width = 128
    let height = 96
    var outputSettings: [String: Any] = [
      AVVideoCodecKey: AVVideoCodecType.h264,
      AVVideoWidthKey: width,
      AVVideoHeightKey: height,
    ]
    if let keyFrameInterval {
      outputSettings[AVVideoCompressionPropertiesKey] = [
        AVVideoMaxKeyFrameIntervalKey: keyFrameInterval,
        AVVideoExpectedSourceFrameRateKey: frameRate,
      ]
    }
    let input = AVAssetWriterInput(
      mediaType: .video,
      outputSettings: outputSettings
    )
    input.expectsMediaDataInRealTime = false
    let adaptor = AVAssetWriterInputPixelBufferAdaptor(
      assetWriterInput: input,
      sourcePixelBufferAttributes: [
        kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
        kCVPixelBufferWidthKey as String: width,
        kCVPixelBufferHeightKey as String: height,
      ]
    )
    writer.add(input)
    XCTAssertTrue(writer.startWriting())
    writer.startSession(atSourceTime: .zero)
    for index in 0..<frameCount {
      let pixelBuffer = try XCTUnwrap(
        makePixelBuffer(
          width: width,
          height: height,
          index: index,
          distinctScenes: distinctScenes
        )
      )
      while !input.isReadyForMoreMediaData {
        RunLoop.current.run(until: Date().addingTimeInterval(0.01))
      }
      XCTAssertTrue(
        adaptor.append(
          pixelBuffer,
          withPresentationTime: CMTime(value: Int64(index), timescale: frameRate)
        )
      )
    }
    input.markAsFinished()
    let finished = expectation(description: "video writer finished")
    writer.finishWriting { finished.fulfill() }
    wait(for: [finished], timeout: 10)
    XCTAssertEqual(writer.status, .completed, writer.error?.localizedDescription ?? "")
    return url
  }

  private func decodeReferenceFrame(
    from asset: AVAsset,
    at requestedTime: CMTime
  ) throws -> (image: CGImage, actualTime: CMTime) {
    let generator = AVAssetImageGenerator(asset: asset)
    generator.appliesPreferredTrackTransform = true
    generator.maximumSize = CGSize(width: 2048, height: 2048)
    generator.requestedTimeToleranceBefore = .zero
    generator.requestedTimeToleranceAfter = .zero
    var actualTime = CMTime.zero
    let image = try generator.copyCGImage(
      at: requestedTime,
      actualTime: &actualTime
    )
    return (image: image, actualTime: actualTime)
  }

  private func makePixelBuffer(
    width: Int,
    height: Int,
    index: Int,
    distinctScenes: Bool = false
  ) -> CVPixelBuffer? {
    var pixelBuffer: CVPixelBuffer?
    guard CVPixelBufferCreate(
      kCFAllocatorDefault,
      width,
      height,
      kCVPixelFormatType_32BGRA,
      nil,
      &pixelBuffer
    ) == kCVReturnSuccess, let pixelBuffer else {
      return nil
    }
    CVPixelBufferLockBaseAddress(pixelBuffer, [])
    defer { CVPixelBufferUnlockBaseAddress(pixelBuffer, []) }
    guard let baseAddress = CVPixelBufferGetBaseAddress(pixelBuffer) else {
      return nil
    }
    let bytes = baseAddress.assumingMemoryBound(to: UInt8.self)
    let bytesPerRow = CVPixelBufferGetBytesPerRow(pixelBuffer)
    for row in 0..<height {
      for column in 0..<width {
        let color: (red: UInt8, green: UInt8, blue: UInt8)
        if distinctScenes {
          let palette: [(red: UInt8, green: UInt8, blue: UInt8)] = [
            (210, 35, 35),
            (35, 210, 65),
            (35, 95, 220),
            (205, 180, 30),
            (175, 45, 210),
            (25, 195, 190),
            (225, 100, 30),
            (75, 75, 210),
            (205, 35, 125),
            (80, 190, 75),
          ]
          let scene = min(index / 20, palette.count - 1)
          let base = palette[scene]
          let bright = (row / 8 + column / 8).isMultiple(of: 2)
          color = bright
            ? base
            : (base.red / 3, base.green / 3, base.blue / 3)
        } else {
          color = (
            UInt8((index * 37) % 255),
            UInt8((index * 71) % 255),
            UInt8((index * 113) % 255)
          )
        }
        let offset = row * bytesPerRow + column * 4
        bytes[offset] = color.blue
        bytes[offset + 1] = color.green
        bytes[offset + 2] = color.red
        bytes[offset + 3] = 255
      }
    }
    return pixelBuffer
  }
}
