import AVFoundation
import Cocoa
import CoreImage
import CoreVideo
import CryptoKit
import FlutterMacOS
import ImageIO
import XCTest
import Vision

@testable import media_fast_view

private final class FakeSecurityScopedResource: SecurityScopedResource {
  init(
    path: String,
    canStart: Bool = true,
    startDelay: TimeInterval = 0,
    stopDelay: TimeInterval = 0
  ) {
    self.path = path
    self.canStart = canStart
    self.startDelay = startDelay
    self.stopDelay = stopDelay
  }

  let path: String
  private let canStart: Bool
  private let startDelay: TimeInterval
  private let stopDelay: TimeInterval
  private(set) var startCount = 0
  private(set) var stopCount = 0

  func startAccessingSecurityScopedResource() -> Bool {
    if startDelay > 0 {
      Thread.sleep(forTimeInterval: startDelay)
    }
    startCount += 1
    return canStart
  }

  func stopAccessingSecurityScopedResource() {
    if stopDelay > 0 {
      Thread.sleep(forTimeInterval: stopDelay)
    }
    stopCount += 1
  }
}

final class RunnerTests: XCTestCase {
  func testNestedAcquisitionsReuseTheOriginalResource() throws {
    let resource = FakeSecurityScopedResource(path: "/Library")
    var resolveCount = 0
    let registry = SecurityScopedAccessRegistry(
      resolver: { _ in
        resolveCount += 1
        return resource
      },
      logWarning: { _ in }
    )
    let bookmark = Data([1]).base64EncodedString()

    XCTAssertEqual(try registry.acquire(bookmark), "/Library")
    XCTAssertEqual(try registry.acquire(bookmark), "/Library")
    XCTAssertEqual(resolveCount, 1)
    XCTAssertEqual(resource.startCount, 1)

    registry.release(bookmark)
    XCTAssertEqual(resource.stopCount, 0)

    registry.release(bookmark)
    XCTAssertEqual(resource.stopCount, 1)
  }

  func testReleaseAllBalancesEveryOpenResource() throws {
    let first = FakeSecurityScopedResource(path: "/First")
    let second = FakeSecurityScopedResource(path: "/Second")
    let registry = SecurityScopedAccessRegistry(
      resolver: { data in
        data == Data([1]) ? first : second
      },
      logWarning: { _ in }
    )

    _ = try registry.acquire(Data([1]).base64EncodedString())
    _ = try registry.acquire(Data([2]).base64EncodedString())
    registry.releaseAll()

    XCTAssertEqual(first.stopCount, 1)
    XCTAssertEqual(second.stopCount, 1)
  }

  func testBookmarkInspectionRunsSlowResolverOffMainAndRepliesExactlyOnce() {
    let resolverFinished = expectation(description: "slow bookmark resolver finished")
    var resolverRanOnMainThread: Bool?
    let handler = BookmarkHandler(
      accessRegistry: SecurityScopedAccessRegistry(logWarning: { _ in }),
      bookmarkResolver: { _ in
        resolverRanOnMainThread = Thread.isMainThread
        Thread.sleep(forTimeInterval: 0.15)
        resolverFinished.fulfill()
        return BookmarkResolution(resolvedPath: "/Library", isStale: true)
      }
    )
    let bookmark = Data([17]).base64EncodedString()
    let responseReceived = expectation(description: "inspect reply received")
    var response: Any?
    var callbackCount = 0
    var callbackRanOnMainThread = false
    let callStarted = Date()

    handler.handle(
      FlutterMethodCall(methodName: "inspectBookmark", arguments: ["bookmarkData": bookmark])
    ) { value in
      callbackCount += 1
      callbackRanOnMainThread = Thread.isMainThread
      response = value
      responseReceived.fulfill()
    }

    XCTAssertLessThan(Date().timeIntervalSince(callStarted), 0.05)
    XCTAssertEqual(callbackCount, 0)
    wait(for: [resolverFinished, responseReceived], timeout: 2)

    XCTAssertEqual(resolverRanOnMainThread, false)
    XCTAssertTrue(callbackRanOnMainThread)
    XCTAssertEqual(callbackCount, 1)
    let payload = response as? [String: Any]
    XCTAssertEqual(payload?["resolvedPath"] as? String, "/Library")
    XCTAssertEqual(payload?["isStale"] as? Bool, true)
  }

  func testLegacyBookmarkStartAndStopRunOffMainAndBalanceSequentially() {
    let resource = FakeSecurityScopedResource(
      path: "/Library",
      startDelay: 0.1,
      stopDelay: 0.1
    )
    var resolveCount = 0
    let registry = SecurityScopedAccessRegistry(
      resolver: { _ in
        resolveCount += 1
        Thread.sleep(forTimeInterval: 0.1)
        return resource
      },
      logWarning: { _ in }
    )
    let handler = BookmarkHandler(accessRegistry: registry)
    let bookmark = Data([18]).base64EncodedString()
    let completed = expectation(description: "legacy access cycle completed")
    var startCallbackCount = 0
    var stopCallbackCount = 0
    var callbacksRanOnMainThread = true
    let callStarted = Date()

    handler.handle(
      FlutterMethodCall(
        methodName: "startAccessingBookmark",
        arguments: ["bookmarkData": bookmark]
      )
    ) { startResponse in
      startCallbackCount += 1
      callbacksRanOnMainThread = callbacksRanOnMainThread && Thread.isMainThread
      XCTAssertEqual(startResponse as? String, "/Library")
      handler.handle(
        FlutterMethodCall(
          methodName: "stopAccessingBookmark",
          arguments: ["bookmarkData": bookmark]
        )
      ) { stopResponse in
        stopCallbackCount += 1
        callbacksRanOnMainThread = callbacksRanOnMainThread && Thread.isMainThread
        XCTAssertNil(stopResponse)
        completed.fulfill()
      }
    }

    XCTAssertLessThan(Date().timeIntervalSince(callStarted), 0.05)
    wait(for: [completed], timeout: 3)

    XCTAssertEqual(startCallbackCount, 1)
    XCTAssertEqual(stopCallbackCount, 1)
    XCTAssertTrue(callbacksRanOnMainThread)
    XCTAssertEqual(resolveCount, 1)
    XCTAssertEqual(resource.startCount, 1)
    XCTAssertEqual(resource.stopCount, 1)
  }

  func testConcurrentRegistryClientsShareResourceUntilFinalRelease() throws {
    let clientCount = 12
    let resource = FakeSecurityScopedResource(path: "/Concurrent Library")
    var resolveCount = 0
    let registry = SecurityScopedAccessRegistry(
      resolver: { _ in
        resolveCount += 1
        return resource
      },
      logWarning: { _ in }
    )
    let bookmark = Data([19]).base64EncodedString()
    let acquired = DispatchSemaphore(value: 0)
    let releaseClients = DispatchSemaphore(value: 0)
    let group = DispatchGroup()
    let errorsLock = NSLock()
    var errors = [Error]()

    for _ in 0..<clientCount {
      group.enter()
      DispatchQueue.global(qos: .utility).async {
        do {
          let resolvedPath = try registry.acquire(bookmark)
          if resolvedPath != "/Concurrent Library" {
            errorsLock.lock()
            errors.append(NSError(domain: "RegistryTests", code: 1))
            errorsLock.unlock()
          }
          acquired.signal()
          releaseClients.wait()
          registry.release(bookmark)
        } catch {
          errorsLock.lock()
          errors.append(error)
          errorsLock.unlock()
        }
        group.leave()
      }
    }

    for _ in 0..<clientCount {
      XCTAssertEqual(acquired.wait(timeout: .now() + 2), .success)
    }
    XCTAssertEqual(resource.startCount, 1)
    XCTAssertEqual(resource.stopCount, 0)
    for _ in 0..<clientCount {
      releaseClients.signal()
    }
    XCTAssertEqual(group.wait(timeout: .now() + 2), .success)

    XCTAssertTrue(errors.isEmpty)
    XCTAssertEqual(resolveCount, 1)
    XCTAssertEqual(resource.startCount, 1)
    XCTAssertEqual(resource.stopCount, 1)
  }

  func testBookmarkInspectionUsesOneResolutionAndReturnsMalformedAndResolverErrors() {
    var resolveCount = 0
    let handler = BookmarkHandler(
      accessRegistry: SecurityScopedAccessRegistry(logWarning: { _ in }),
      bookmarkResolver: { _ in
        resolveCount += 1
        return BookmarkResolution(resolvedPath: "/Stale Library", isStale: true)
      }
    )
    let bookmark = Data([20]).base64EncodedString()
    let inspected = expectation(description: "bookmark inspected once")
    var response: Any?
    handler.handle(
      FlutterMethodCall(methodName: "inspectBookmark", arguments: ["bookmarkData": bookmark])
    ) { value in
      response = value
      inspected.fulfill()
    }
    wait(for: [inspected], timeout: 2)

    XCTAssertEqual(resolveCount, 1)
    XCTAssertEqual((response as? [String: Any])?["resolvedPath"] as? String, "/Stale Library")
    XCTAssertEqual((response as? [String: Any])?["isStale"] as? Bool, true)

    let malformed = expectation(description: "malformed bookmark rejected")
    var malformedResponse: Any?
    handler.handle(
      FlutterMethodCall(methodName: "inspectBookmark", arguments: ["bookmarkData": "not base64"])
    ) { value in
      malformedResponse = value
      malformed.fulfill()
    }
    wait(for: [malformed], timeout: 2)
    XCTAssertEqual((malformedResponse as? FlutterError)?.code, "INVALID_BOOKMARK_DATA")

    let failingHandler = BookmarkHandler(
      accessRegistry: SecurityScopedAccessRegistry(logWarning: { _ in }),
      bookmarkResolver: { _ in
        throw NSError(
          domain: "BookmarkHandlerTests",
          code: 1,
          userInfo: [NSLocalizedDescriptionKey: "resolver failed"]
        )
      }
    )
    let failed = expectation(description: "resolver failure returned")
    var failureResponse: Any?
    failingHandler.handle(
      FlutterMethodCall(methodName: "inspectBookmark", arguments: ["bookmarkData": bookmark])
    ) { value in
      failureResponse = value
      failed.fulfill()
    }
    wait(for: [failed], timeout: 2)
    XCTAssertEqual((failureResponse as? FlutterError)?.code, "BOOKMARK_RESOLUTION_FAILED")
  }

  func testMoveKeepBothReceiptsPreservePreparedAndCompletedDestinations() throws {
    let root = try makeTransferTestDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let sourceDirectory = root.appendingPathComponent("source", isDirectory: true)
    let destinationDirectory = root.appendingPathComponent("destination", isDirectory: true)
    try FileManager.default.createDirectory(
      at: sourceDirectory,
      withIntermediateDirectories: true
    )
    try FileManager.default.createDirectory(
      at: destinationDirectory,
      withIntermediateDirectories: true
    )

    let source = sourceDirectory.appendingPathComponent("photo.jpg")
    let requestedDestination = destinationDirectory.appendingPathComponent("photo.jpg")
    let existingDestination = Data("existing collision".utf8)
    let sourceBytes = Data("source bytes stay identifiable".utf8)
    try sourceBytes.write(to: source)
    try existingDestination.write(to: requestedDestination)
    let sourceDate = Date(timeIntervalSince1970: 1_672_531_200.125)
    try FileManager.default.setAttributes(
      [.modificationDate: sourceDate],
      ofItemAtPath: source.path
    )
    let sourceBefore = try fileMetadata(at: source)
    let receipt = root.appendingPathComponent("prepared-receipt.json")

    try FileManager.default.setAttributes(
      [.posixPermissions: NSNumber(value: 0o555)],
      ofItemAtPath: destinationDirectory.path
    )
    defer {
      try? FileManager.default.setAttributes(
        [.posixPermissions: NSNumber(value: 0o755)],
        ofItemAtPath: destinationDirectory.path
      )
    }
    let blockedResult = waitForTransfer(
      method: "moveItem",
      arguments: [
        "sourcePath": source.path,
        "destinationPath": requestedDestination.path,
        "conflictStrategy": "keepBoth",
        "journalReceiptPath": receipt.path,
      ]
    )
    try FileManager.default.setAttributes(
      [.posixPermissions: NSNumber(value: 0o755)],
      ofItemAtPath: destinationDirectory.path
    )

    XCTAssertTrue(blockedResult is FlutterError)
    let prepared = try readTransferReceipt(at: receipt)
    let resolvedDestination = destinationDirectory.appendingPathComponent("photo 2.jpg")
    XCTAssertEqual(prepared["phase"] as? String, "prepared")
    XCTAssertEqual(prepared["sourcePath"] as? String, source.path)
    XCTAssertEqual(prepared["requestedSourcePath"] as? String, source.path)
    XCTAssertNotNil(prepared["sourceDevice"] as? NSNumber)
    XCTAssertNotNil(prepared["sourceInode"] as? NSNumber)
    XCTAssertEqual(prepared["destinationPath"] as? String, resolvedDestination.path)
    XCTAssertEqual(prepared["renamed"] as? Bool, true)
    XCTAssertEqual(prepared["sourceSize"] as? Int, sourceBefore.size)
    XCTAssertEqual(
      prepared["sourceModifiedEpochMs"] as? Int,
      sourceBefore.modifiedEpochMs
    )
    XCTAssertTrue(FileManager.default.fileExists(atPath: source.path))
    XCTAssertEqual(try Data(contentsOf: source), sourceBytes)
    XCTAssertEqual(try fileMetadata(at: source).modifiedEpochMs, sourceBefore.modifiedEpochMs)

    let completedReceipt = root.appendingPathComponent("completed-receipt.json")
    let moved = waitForTransfer(
      method: "moveItem",
      arguments: [
        "sourcePath": source.path,
        "destinationPath": requestedDestination.path,
        "conflictStrategy": "keepBoth",
        "journalReceiptPath": completedReceipt.path,
      ]
    )
    let payload = try XCTUnwrap(moved as? [String: Any])
    let completed = try readTransferReceipt(at: completedReceipt)
    XCTAssertEqual(payload["destinationPath"] as? String, resolvedDestination.path)
    XCTAssertEqual(completed["phase"] as? String, "completed")
    XCTAssertEqual(completed["requestedSourcePath"] as? String, source.path)
    XCTAssertEqual(completed["sourceDevice"] as? NSNumber, prepared["sourceDevice"] as? NSNumber)
    XCTAssertEqual(completed["sourceInode"] as? NSNumber, prepared["sourceInode"] as? NSNumber)
    XCTAssertEqual(completed["destinationPath"] as? String, resolvedDestination.path)
    XCTAssertEqual(completed["renamed"] as? Bool, true)
    XCTAssertEqual(completed["sourceSize"] as? Int, sourceBefore.size)
    XCTAssertEqual(
      completed["sourceModifiedEpochMs"] as? Int,
      sourceBefore.modifiedEpochMs
    )
    XCTAssertEqual(try Data(contentsOf: resolvedDestination), sourceBytes)
    XCTAssertEqual(try Data(contentsOf: requestedDestination), existingDestination)
    XCTAssertFalse(FileManager.default.fileExists(atPath: source.path))
  }

  func testDirectoryMoveReceiptVerifiesOriginalPhysicalIdentity() throws {
    let root = try makeTransferTestDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let source = root.appendingPathComponent("source-tree", isDirectory: true)
    let destination = root.appendingPathComponent("moved-tree", isDirectory: true)
    let other = root.appendingPathComponent("unrelated-tree", isDirectory: true)
    try FileManager.default.createDirectory(at: source, withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: other, withIntermediateDirectories: true)
    try Data("nested fixture".utf8).write(to: source.appendingPathComponent("photo.jpg"))
    let receipt = root.appendingPathComponent("directory-receipt.json")
    let moved = waitForTransfer(method: "moveItem", arguments: [
      "sourcePath": source.path,
      "destinationPath": destination.path,
      "journalReceiptPath": receipt.path,
    ])
    XCTAssertNotNil(moved as? [String: Any])
    let payload = try readTransferReceipt(at: receipt)
    let device = try XCTUnwrap(payload["sourceDevice"] as? NSNumber)
    let inode = try XCTUnwrap(payload["sourceInode"] as? NSNumber)
    XCTAssertEqual(payload["sameVolume"] as? Bool, true)
    XCTAssertEqual(waitForTransfer(method: "verifyFileSystemIdentity", arguments: [
      "path": destination.path, "device": device, "inode": inode,
    ]) as? Bool, true)
    XCTAssertEqual(waitForTransfer(method: "verifyFileSystemIdentity", arguments: [
      "path": other.path, "device": device, "inode": inode,
    ]) as? Bool, false)
    XCTAssertTrue(waitForTransfer(method: "verifyFileSystemIdentity", arguments: [
      "path": source.path, "device": device, "inode": inode,
    ]) is FlutterError)
  }

  func testCopyItemStampsNestedMediaWithoutChangingSourceIdentity() throws {
    let root = try makeTransferTestDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let source = root.appendingPathComponent("source/Album", isDirectory: true)
    let nested = source.appendingPathComponent("Nested", isDirectory: true)
    let destinationParent = root.appendingPathComponent("destination", isDirectory: true)
    try FileManager.default.createDirectory(at: nested, withIntermediateDirectories: true)
    try FileManager.default.createDirectory(
      at: destinationParent,
      withIntermediateDirectories: true
    )

    let firstFile = source.appendingPathComponent("first.jpg")
    let secondFile = nested.appendingPathComponent("second.jpg")
    let firstBytes = Data(repeating: 0x31, count: 4096)
    let secondBytes = Data(repeating: 0x72, count: 8192)
    try firstBytes.write(to: firstFile)
    try secondBytes.write(to: secondFile)
    let firstSourceDate = Date(timeIntervalSince1970: 1_577_836_800.125)
    let secondSourceDate = Date(timeIntervalSince1970: 1_672_531_200.375)
    try FileManager.default.setAttributes(
      [.modificationDate: firstSourceDate],
      ofItemAtPath: firstFile.path
    )
    try FileManager.default.setAttributes(
      [.modificationDate: secondSourceDate],
      ofItemAtPath: secondFile.path
    )
    let firstBefore = try fileMetadata(at: firstFile)
    let secondBefore = try fileMetadata(at: secondFile)
    let sourceBefore = try fileMetadata(at: source)
    let receipt = root.appendingPathComponent("copy-receipt.json")
    let destination = destinationParent.appendingPathComponent("Album", isDirectory: true)

    let copied = waitForTransfer(
      method: "copyItem",
      arguments: [
        "sourcePath": source.path,
        "destinationPath": destination.path,
        "conflictStrategy": "fail",
        "journalReceiptPath": receipt.path,
      ]
    )
    let payload = try XCTUnwrap(copied as? [String: Any])
    let completed = try readTransferReceipt(at: receipt)
    XCTAssertEqual(payload["destinationPath"] as? String, destination.path)
    XCTAssertEqual(completed["phase"] as? String, "completed")
    XCTAssertEqual(completed["destinationPath"] as? String, destination.path)
    XCTAssertEqual(
      completed["sourceModifiedEpochMs"] as? Int,
      try fileMetadata(at: source).modifiedEpochMs
    )
    XCTAssertTrue(FileManager.default.fileExists(atPath: source.path))
    let sourceAfter = try fileMetadata(at: source)
    XCTAssertEqual(sourceAfter.modifiedEpochMs, sourceBefore.modifiedEpochMs)
    XCTAssertEqual(sourceAfter.mediaId, sourceBefore.mediaId)
    XCTAssertEqual(try Data(contentsOf: firstFile), firstBytes)
    XCTAssertEqual(try Data(contentsOf: secondFile), secondBytes)

    let firstAfter = try fileMetadata(at: destination.appendingPathComponent("first.jpg"))
    let secondAfter = try fileMetadata(at: destination.appendingPathComponent("Nested/second.jpg"))
    XCTAssertEqual(
      try Data(contentsOf: destination.appendingPathComponent("first.jpg")), firstBytes)
    XCTAssertEqual(
      try Data(contentsOf: destination.appendingPathComponent("Nested/second.jpg")), secondBytes)
    XCTAssertEqual(try fileMetadata(at: firstFile).modifiedEpochMs, firstBefore.modifiedEpochMs)
    XCTAssertEqual(try fileMetadata(at: secondFile).modifiedEpochMs, secondBefore.modifiedEpochMs)
    XCTAssertEqual(try fileMetadata(at: firstFile).mediaId, firstBefore.mediaId)
    XCTAssertEqual(try fileMetadata(at: secondFile).mediaId, secondBefore.mediaId)
    XCTAssertGreaterThanOrEqual(
      firstAfter.modifiedEpochMs - firstBefore.modifiedEpochMs,
      2
    )
    XCTAssertGreaterThanOrEqual(
      secondAfter.modifiedEpochMs - secondBefore.modifiedEpochMs,
      2
    )
    XCTAssertNotEqual(firstAfter.mediaId, firstBefore.mediaId)
    XCTAssertNotEqual(secondAfter.mediaId, secondBefore.mediaId)
  }

  func testMaximumReaderInspectsEveryGeneratedPresentationFrame() throws {
    let fixture = try makeVideoFixture(colors: [
      (255, 0, 0),
      (0, 255, 0),
      (0, 0, 255),
    ])
    defer { try? FileManager.default.removeItem(at: fixture.url) }

    let registry = SecurityScopedAccessRegistry(logWarning: { _ in })
    let reader = try MaximumVideoFrameReader(
      path: fixture.url.path,
      bookmarkData: nil,
      accessRegistry: registry
    )
    let firstChunk = try reader.readChunk(maximumCount: 128)
    let secondChunk = try reader.readChunk(maximumCount: 128)

    let firstFrames = try XCTUnwrap(firstChunk.payload["frames"] as? [[String: Any]])
    XCTAssertEqual(firstFrames.count, 3)
    XCTAssertTrue(firstChunk.isComplete)
    XCTAssertTrue(secondChunk.isComplete)
    let presentationValues = try firstFrames.map { frame in
      try XCTUnwrap(frame["presentationTimeValue"] as? Int64)
    }
    let presentationScales = try firstFrames.map { frame in
      try XCTUnwrap(frame["presentationTimeScale"] as? Int)
    }
    XCTAssertEqual(presentationScales.count, 3)
    XCTAssertTrue(presentationScales.allSatisfy { $0 > 0 })
    XCTAssertEqual(presentationValues, presentationValues.sorted())
    XCTAssertEqual(presentationValues[0], 0)
    XCTAssertGreaterThan(presentationValues[1], presentationValues[0])
    XCTAssertGreaterThan(presentationValues[2], presentationValues[1])
  }

  func testMaximumReaderCancellationReleasesSecurityScopedBookmark() throws {
    let fixture = try makeVideoFixture(colors: [(255, 0, 0)])
    defer { try? FileManager.default.removeItem(at: fixture.url) }
    let resource = FakeSecurityScopedResource(path: fixture.url.path)
    let registry = SecurityScopedAccessRegistry(
      resolver: { _ in resource },
      logWarning: { _ in }
    )
    let bookmark = Data([99]).base64EncodedString()
    _ = try registry.acquire(bookmark)

    let reader = try MaximumVideoFrameReader(
      path: fixture.url.path,
      bookmarkData: bookmark,
      accessRegistry: registry
    )
    reader.cancel()
    reader.releaseBookmark()

    XCTAssertEqual(resource.startCount, 1)
    XCTAssertEqual(resource.stopCount, 1)
  }

  func testCancelledTrackLoadingStopsBeforeReturningToCaller() throws {
    let fixture = try makeVideoFixture(colors: [(255, 0, 0)])
    defer { try? FileManager.default.removeItem(at: fixture.url) }
    let cancellation = VisionCancellationToken()
    cancellation.cancel()
    let asset = AVURLAsset(url: fixture.url)

    let started = Date()
    XCTAssertThrowsError(
      try VideoPreparationAssetLoader.videoTrack(
        in: asset,
        path: fixture.url.path,
        cancellation: cancellation
      )
    ) { error in
      XCTAssertEqual(
        (error as NSError).localizedDescription,
        "Thumbnail generation was cancelled"
      )
    }
    XCTAssertLessThan(Date().timeIntervalSince(started), 1)
  }

  func testVideoPreparationFailurePreservesNativeErrorDetails() {
    let underlying = NSError(
      domain: "CoreMediaErrorDomain",
      code: -12848,
      userInfo: [NSLocalizedDescriptionKey: "unsupported container"]
    )
    let native = NSError(
      domain: "AVFoundationErrorDomain",
      code: -11829,
      userInfo: [
        NSLocalizedDescriptionKey: "Cannot Open",
        NSUnderlyingErrorKey: underlying,
      ]
    )
    let failure = VideoPreparationFailure(
      path: "/library/video.mp4",
      stage: .opening,
      error: native,
      diagnosis: "The container format is unknown from the bounded file header."
    )

    XCTAssertEqual(failure.stage, .opening)
    XCTAssertEqual(failure.nativeErrorDomain, "AVFoundationErrorDomain")
    XCTAssertEqual(failure.nativeErrorCode, -11829)
    XCTAssertEqual(failure.underlyingErrorDomain, "CoreMediaErrorDomain")
    XCTAssertEqual(failure.underlyingErrorCode, -12848)
    XCTAssertEqual(failure.nativeErrorDescription, "Cannot Open")
    XCTAssertEqual(failure.underlyingError, "unsupported container")
    XCTAssertEqual(failure.diagnosticDetails["domain"] as? String, "AVFoundationErrorDomain")
    XCTAssertEqual(failure.diagnosticDetails["code"] as? Int, -11829)
    XCTAssertEqual(failure.diagnosticDetails["underlyingDomain"] as? String, "CoreMediaErrorDomain")
    XCTAssertEqual(failure.diagnosticDetails["underlyingCode"] as? Int, -12848)
  }

  func testLateDecodeFailureRetainsFramesAlreadyDecoded() {
    let native = NSError(
      domain: "AVFoundationErrorDomain",
      code: -11800,
      userInfo: [NSLocalizedDescriptionKey: "The decoder failed after a bad sample"]
    )
    let failure = VideoPreparationFailure(
      path: "/library/late-failure.mov",
      stage: .decoding,
      error: native,
      availableFrameCount: 17,
      lastTimestampMilliseconds: 566
    )

    XCTAssertEqual(failure.stage, .decoding)
    XCTAssertEqual(failure.availableFrameCount, 17)
    XCTAssertEqual(failure.lastTimestampMilliseconds, 566)
    XCTAssertEqual(failure.diagnosticDetails["availableFrameCount"] as? Int, 17)
    XCTAssertEqual(failure.diagnosticDetails["lastTimestampMilliseconds"] as? Int, 566)
  }

  func testMpegTransportStreamInMp4HeaderGetsActionableDiagnosis() throws {
    let url = FileManager.default.temporaryDirectory
      .appendingPathComponent(UUID().uuidString)
      .appendingPathExtension("mp4")
    let packet = [UInt8](repeating: 0, count: 188)
    var data = Data()
    for _ in 0..<3 {
      var mpegPacket = packet
      mpegPacket[0] = 0x47
      data.append(contentsOf: mpegPacket)
    }
    try data.write(to: url)
    defer { try? FileManager.default.removeItem(at: url) }

    let diagnosis = VideoContainerHeaderInspector.openingDiagnosis(for: url.path)

    XCTAssertTrue(diagnosis.contains("MPEG transport stream"))
    XCTAssertTrue(diagnosis.contains(".mp4"))
    XCTAssertTrue(diagnosis.contains("Create a compatible converted copy"))
    XCTAssertTrue(diagnosis.contains("changing the extension alone is not conversion"))
  }

  func testBundledMpegTransportStreamFixtureUsesBookmarkScope() throws {
    let fixture = try XCTUnwrap(
      Bundle(for: RunnerTests.self).url(
        forResource: "mpeg_transport_stream",
        withExtension: "mp4"
      )
    )
    let resource = FakeSecurityScopedResource(path: fixture.path)
    let registry = SecurityScopedAccessRegistry(
      resolver: { _ in resource },
      logWarning: { _ in }
    )
    let bookmark = Data([77]).base64EncodedString()

    _ = try registry.acquire(bookmark)
    defer { registry.release(bookmark) }

    XCTAssertTrue(FileManager.default.fileExists(atPath: fixture.path))
    XCTAssertTrue(
      VideoContainerHeaderInspector.openingDiagnosis(for: fixture.path)
        .contains("MPEG transport stream")
    )
    do {
      _ = try MaximumVideoFrameReader(
        path: fixture.path,
        bookmarkData: bookmark,
        accessRegistry: registry
      )
      XCTFail("The MPEG-TS fixture should not be accepted as an MP4 asset")
    } catch let failure as VideoPreparationFailure {
      XCTAssertEqual(failure.stage, .opening)
      XCTAssertTrue(failure.localizedDescription.contains("MPEG transport stream"))
    }
    XCTAssertEqual(resource.startCount, 1)
    XCTAssertEqual(resource.stopCount, 0)
  }

  func testLongVideoChunksStayBoundedAndCancellationIsPrompt() throws {
    let fixture = try makeVideoFixture(
      colors: Array(repeating: (255, 0, 0), count: 180)
    )
    defer { try? FileManager.default.removeItem(at: fixture.url) }
    let reader = try MaximumVideoFrameReader(
      path: fixture.url.path,
      bookmarkData: nil,
      accessRegistry: SecurityScopedAccessRegistry(logWarning: { _ in })
    )

    let firstChunk = try reader.readChunk(maximumCount: 32)
    let frames = try XCTUnwrap(firstChunk.payload["frames"] as? [[String: Any]])
    XCTAssertEqual(frames.count, 32)
    XCTAssertFalse(firstChunk.isComplete)

    let readFinished = expectation(description: "in-flight read cancelled")
    DispatchQueue.global(qos: .utility).async {
      _ = try? reader.readChunk(maximumCount: 128)
      readFinished.fulfill()
    }
    Thread.sleep(forTimeInterval: 0.01)
    let started = Date()
    reader.cancel()
    XCTAssertLessThan(Date().timeIntervalSince(started), 1)
    wait(for: [readFinished], timeout: 1)
    XCTAssertThrowsError(try reader.readChunk(maximumCount: 32))
  }

  func testVisionUsesRevisionOneAndRanksMatchingFrameAheadOfUnrelatedFrame() throws {
    let fixture = try makeVideoFixture(colors: [
      (255, 0, 0),
      (0, 0, 255),
    ])
    defer { try? FileManager.default.removeItem(at: fixture.url) }
    let queryURL = try makePNGFixture(color: (255, 0, 0))
    defer { try? FileManager.default.removeItem(at: queryURL) }
    let resizedQueryURL = try makePNGFixture(
      color: (255, 0, 0),
      width: 64,
      height: 48
    )
    defer { try? FileManager.default.removeItem(at: resizedQueryURL) }
    guard let queryImage = ThumbnailHandler.imageAtPath(queryURL.path),
          let queryPrints = try ThumbnailHandler.featurePrints(for: queryImage) else {
      XCTFail("Could not create the Vision query feature print")
      return
    }

    let result = try ThumbnailHandler.bestVisionFrame(
      path: fixture.url.path,
      requestedTime: CMTime(value: 0, timescale: 30),
      verificationTimes: [
        CMTime(value: 0, timescale: 30),
        CMTime(value: 1, timescale: 30),
      ],
      queryPrints: queryPrints,
      cancellation: VisionCancellationToken()
    )

    let match = try XCTUnwrap(result)
    let unrelated = try XCTUnwrap(ThumbnailHandler.bestVisionFrame(
      path: fixture.url.path,
      requestedTime: CMTime(value: 1, timescale: 30),
      verificationTimes: [CMTime(value: 1, timescale: 30)],
      queryPrints: queryPrints,
      cancellation: VisionCancellationToken()
    ))
    let resizedImage = try XCTUnwrap(
      ThumbnailHandler.imageAtPath(resizedQueryURL.path)
    )
    let resizedPrints = try XCTUnwrap(
      ThumbnailHandler.featurePrints(for: resizedImage)
    )
    let resizedMatch = try XCTUnwrap(ThumbnailHandler.bestVisionFrame(
      path: fixture.url.path,
      requestedTime: CMTime(value: 0, timescale: 30),
      verificationTimes: [CMTime(value: 0, timescale: 30)],
      queryPrints: resizedPrints,
      cancellation: VisionCancellationToken()
    ))
    let crop = try XCTUnwrap(queryImage.cropping(to: CGRect(
      x: 16,
      y: 0,
      width: 96,
      height: 96
    )))
    let cropPrints = try XCTUnwrap(
      ThumbnailHandler.featurePrints(for: crop)
    )
    let cropMatch = try XCTUnwrap(ThumbnailHandler.bestVisionFrame(
      path: fixture.url.path,
      requestedTime: CMTime(value: 0, timescale: 30),
      verificationTimes: [CMTime(value: 0, timescale: 30)],
      queryPrints: cropPrints,
      cancellation: VisionCancellationToken()
    ))
    XCTAssertEqual(match.presentationTime.value, 0)
    XCTAssertGreaterThan(match.presentationTime.timescale, 0)
    XCTAssertLessThan(match.distance, 18.0)
    XCTAssertLessThan(resizedMatch.distance, 25.0)
    XCTAssertLessThan(cropMatch.distance, 35.0)
    XCTAssertGreaterThan(unrelated.distance, 18.0)
    XCTAssertLessThan(match.distance, unrelated.distance)
  }

  func testVisionEqualDistancePrefersEarlierActualPresentationTime() throws {
    let fixture = try makeVideoFixture(colors: [
      (255, 0, 0),
      (255, 0, 0),
    ])
    defer { try? FileManager.default.removeItem(at: fixture.url) }
    let queryURL = try makePNGFixture(color: (255, 0, 0))
    defer { try? FileManager.default.removeItem(at: queryURL) }
    let queryImage = try XCTUnwrap(ThumbnailHandler.imageAtPath(queryURL.path))
    let queryPrints = try XCTUnwrap(
      try ThumbnailHandler.featurePrints(for: queryImage)
    )

    // Reverse the request order so the result proves selection is based on
    // actual PTS, rather than whichever equal-distance frame arrived first.
    let result = try XCTUnwrap(ThumbnailHandler.bestVisionFrame(
      path: fixture.url.path,
      requestedTime: CMTime(value: 1, timescale: 30),
      verificationTimes: [
        CMTime(value: 1, timescale: 30),
        CMTime(value: 0, timescale: 30),
      ],
      queryPrints: queryPrints,
      cancellation: VisionCancellationToken()
    ))

    XCTAssertEqual(CMTimeCompare(result.presentationTime, .zero), 0)
  }

  func testVisionQueryBytesMatchIdenticallyFromTwoPaths() throws {
    let fixture = try makeVideoFixture(colors: [
      (255, 0, 0),
      (0, 255, 0),
      (0, 0, 255),
    ])
    defer { try? FileManager.default.removeItem(at: fixture.url) }

    let localQueryURL = try makePNGFixture(color: (255, 0, 0))
    defer { try? FileManager.default.removeItem(at: localQueryURL) }
    let downloadedQueryURL = FileManager.default.temporaryDirectory
      .appendingPathComponent(UUID().uuidString)
      .appendingPathExtension("png")
    try FileManager.default.copyItem(at: localQueryURL, to: downloadedQueryURL)
    defer { try? FileManager.default.removeItem(at: downloadedQueryURL) }

    XCTAssertEqual(
      try Data(contentsOf: localQueryURL),
      try Data(contentsOf: downloadedQueryURL)
    )

    let localImage = try XCTUnwrap(
      ThumbnailHandler.imageAtPath(localQueryURL.path)
    )
    let downloadedImage = try XCTUnwrap(
      ThumbnailHandler.imageAtPath(downloadedQueryURL.path)
    )
    let localPrints = try XCTUnwrap(
      try ThumbnailHandler.featurePrints(for: localImage)
    )
    let downloadedPrints = try XCTUnwrap(
      try ThumbnailHandler.featurePrints(for: downloadedImage)
    )
    let localMatch = try XCTUnwrap(ThumbnailHandler.bestVisionFrame(
      path: fixture.url.path,
      requestedTime: CMTime(value: 0, timescale: 30),
      verificationTimes: [
        CMTime(value: 0, timescale: 30),
        CMTime(value: 1, timescale: 30),
        CMTime(value: 2, timescale: 30),
      ],
      queryPrints: localPrints,
      cancellation: VisionCancellationToken()
    ))
    let downloadedMatch = try XCTUnwrap(ThumbnailHandler.bestVisionFrame(
      path: fixture.url.path,
      requestedTime: CMTime(value: 0, timescale: 30),
      verificationTimes: [
        CMTime(value: 0, timescale: 30),
        CMTime(value: 1, timescale: 30),
        CMTime(value: 2, timescale: 30),
      ],
      queryPrints: downloadedPrints,
      cancellation: VisionCancellationToken()
    ))

    XCTAssertEqual(localMatch.distance, downloadedMatch.distance, accuracy: 0)
    XCTAssertEqual(
      CMTimeCompare(localMatch.presentationTime, downloadedMatch.presentationTime),
      0
    )
    XCTAssertEqual(
      localMatch.timestampMilliseconds,
      downloadedMatch.timestampMilliseconds
    )
  }

  func testVisionCandidatesAreGroupedOncePerVideo() {
    let groups = ThumbnailHandler.visionCandidateGroups(from: [
      [
        "mediaId": "video-a",
        "path": "/library/a.mp4",
        "timestampMilliseconds": 100,
        "verificationTimestampMilliseconds": [67, 100, 133],
      ],
      [
        "mediaId": "video-b",
        "path": "/library/b.mp4",
        "timestampMilliseconds": 200,
      ],
      [
        "mediaId": "video-a",
        "path": "/library/a.mp4",
        "timestampMilliseconds": 500,
      ],
    ])

    XCTAssertEqual(groups.count, 2)
    XCTAssertEqual(groups[0].path, "/library/a.mp4")
    XCTAssertEqual(groups[0].candidates.count, 2)
    XCTAssertEqual(groups[0].candidates[0].verificationTimes.count, 3)
    XCTAssertEqual(groups[1].path, "/library/b.mp4")
    XCTAssertEqual(groups[1].candidates.count, 1)
  }

  func testVisionCandidateGroupsRetainQueryAndSourceIdentity() {
    let groups = ThumbnailHandler.visionCandidateGroups(from: [
      [
        "queryId": "query-a",
        "sourceFingerprint": "video-fingerprint",
        "mediaId": "video-a",
        "path": "/library/a.mp4",
        "timestampMilliseconds": 100,
      ],
    ])

    XCTAssertEqual(groups.count, 1)
    XCTAssertEqual(groups[0].candidates[0].queryId, "query-a")
    XCTAssertEqual(
      groups[0].candidates[0].sourceFingerprint,
      "video-fingerprint"
    )
  }

  func testVisionFramePrintCacheIsBoundedAndEvictsLeastRecentlyUsedEntry() throws {
    let queryURL = try makePNGFixture(color: (255, 0, 0))
    defer { try? FileManager.default.removeItem(at: queryURL) }
    let image = try XCTUnwrap(ThumbnailHandler.imageAtPath(queryURL.path))
    let prints = try XCTUnwrap(ThumbnailHandler.featurePrints(for: image))
    let cache = VisionFramePrintCache()

    for index in 0...128 {
      cache.insert(
        sourceFingerprint: "video-\(index)",
        presentationTime: CMTime(value: Int64(index), timescale: 30),
        prints: prints
      )
    }

    XCTAssertEqual(cache.count, 128)
    XCTAssertNil(cache.value(
      sourceFingerprint: "video-0",
      presentationTime: CMTime(value: 0, timescale: 30)
    ))
    XCTAssertNotNil(cache.value(
      sourceFingerprint: "video-128",
      presentationTime: CMTime(value: 128, timescale: 30)
    ))
  }

  func testVisionSessionCachePreservesScoresAndAvoidsRepeatedFeaturePrints() throws {
    let fixture = try makeVideoFixture(colors: [
      (255, 0, 0),
      (0, 255, 0),
      (0, 0, 255),
    ])
    defer { try? FileManager.default.removeItem(at: fixture.url) }
    let queryURL = try makePNGFixture(color: (255, 0, 0))
    defer { try? FileManager.default.removeItem(at: queryURL) }
    let queryImage = try XCTUnwrap(ThumbnailHandler.imageAtPath(queryURL.path))
    let queryPrints = try XCTUnwrap(
      ThumbnailHandler.featurePrints(for: queryImage)
    )
    let verifier = try XCTUnwrap(
      ThumbnailHandler.VisionVideoVerifier(path: fixture.url.path)
    )
    let times = [
      CMTime(value: 0, timescale: 30),
      CMTime(value: 1, timescale: 30),
    ]

    ThumbnailHandler.resetTestVisionFeaturePrintCount()
    let uncachedStart = Date()
    let uncachedFirst = try XCTUnwrap(ThumbnailHandler.bestVisionFrame(
      verifier: verifier,
      requestedTime: times[0],
      verificationTimes: times,
      queryPrints: queryPrints,
      cancellation: VisionCancellationToken()
    ))
    let uncachedSecond = try XCTUnwrap(ThumbnailHandler.bestVisionFrame(
      verifier: verifier,
      requestedTime: times[0],
      verificationTimes: times,
      queryPrints: queryPrints,
      cancellation: VisionCancellationToken()
    ))
    let uncachedDuration = Date().timeIntervalSince(uncachedStart)
    let uncachedPrintCount = ThumbnailHandler.testVisionFeaturePrintCount

    ThumbnailHandler.resetTestVisionFeaturePrintCount()
    let cache = VisionFramePrintCache()
    let cachedStart = Date()
    let cachedFirst = try XCTUnwrap(ThumbnailHandler.bestVisionFrame(
      verifier: verifier,
      requestedTime: times[0],
      verificationTimes: times,
      queryPrints: queryPrints,
      cancellation: VisionCancellationToken(),
      cache: cache,
      sourceFingerprint: "fixture",
      throwOnNoFrame: true
    ))
    let cachedSecond = try XCTUnwrap(ThumbnailHandler.bestVisionFrame(
      verifier: verifier,
      requestedTime: times[0],
      verificationTimes: times,
      queryPrints: queryPrints,
      cancellation: VisionCancellationToken(),
      cache: cache,
      sourceFingerprint: "fixture",
      throwOnNoFrame: true
    ))
    let cachedDuration = Date().timeIntervalSince(cachedStart)
    let cachedPrintCount = ThumbnailHandler.testVisionFeaturePrintCount

    XCTAssertEqual(uncachedFirst.presentationTime, cachedFirst.presentationTime)
    XCTAssertEqual(uncachedSecond.presentationTime, cachedSecond.presentationTime)
    XCTAssertEqual(uncachedFirst.distance, cachedFirst.distance, accuracy: 0.0001)
    XCTAssertEqual(uncachedSecond.distance, cachedSecond.distance, accuracy: 0.0001)
    XCTAssertLessThan(cachedPrintCount, uncachedPrintCount)
    XCTAssertEqual(cachedPrintCount, 4)
    XCTAssertEqual(uncachedPrintCount, 8)
    let timingAttachment = XCTAttachment(
      string: "uncached=\(uncachedDuration)s cached=\(cachedDuration)s " +
        "uncachedPrints=\(uncachedPrintCount) cachedPrints=\(cachedPrintCount)"
    )
    timingAttachment.name = "Vision cache same-workload timing"
    timingAttachment.lifetime = .keepAlways
    add(timingAttachment)
  }

  func testVisionSessionMethodLifecycleReturnsMatchesAndProgress() throws {
    let fixture = try makeVideoFixture(colors: [
      (255, 0, 0),
      (0, 0, 255),
    ])
    defer { try? FileManager.default.removeItem(at: fixture.url) }
    let queryURL = try makePNGFixture(color: (255, 0, 0))
    defer { try? FileManager.default.removeItem(at: queryURL) }
    let handler = ThumbnailHandler(
      accessRegistry: SecurityScopedAccessRegistry(logWarning: { _ in })
    )
    var progressEvents = [[String: Any]]()
    handler.setVisionSessionProgressEmitter { payload in
      progressEvents.append(payload)
    }
    ThumbnailHandler.resetTestVisionFeaturePrintCount()

    let started = expectation(description: "Vision session started")
    handler.handle(
      FlutterMethodCall(
        methodName: "startVisionSession",
        arguments: [
          "sessionId": "session-lifecycle",
          "queries": [[
            "queryId": "query-a",
            "path": queryURL.path,
          ], [
            "queryId": "query-b",
            "path": queryURL.path,
          ]],
        ]
      )
    ) { response in
      XCTAssertFalse(response is FlutterError)
      XCTAssertEqual((response as? [String: Any])?["started"] as? Bool, true)
      started.fulfill()
    }
    wait(for: [started], timeout: 5)

    let verified = expectation(description: "Vision batch verified")
    var batch: [String: Any]?
    handler.handle(
      FlutterMethodCall(
        methodName: "verifyVisionSessionBatch",
        arguments: [
          "sessionId": "session-lifecycle",
          "requestId": "batch-lifecycle",
          "candidates": [[
            "queryId": "query-a",
            "mediaId": "video-a",
            "path": fixture.url.path,
            "sourceFingerprint": "fixture-source",
            "timestampMilliseconds": 0,
            "verificationTimestampMilliseconds": [0],
          ], [
            "queryId": "query-b",
            "mediaId": "video-a",
            "path": fixture.url.path,
            "sourceFingerprint": "fixture-source",
            "timestampMilliseconds": 0,
            "verificationTimestampMilliseconds": [0],
          ]],
        ]
      )
    ) { response in
      batch = response as? [String: Any]
      XCTAssertFalse(response is FlutterError)
      verified.fulfill()
    }
    wait(for: [verified], timeout: 10)

    let matches = batch?["matches"] as? [[String: Any]]
    XCTAssertEqual(matches?.count, 2)
    XCTAssertEqual(
      Set(matches?.compactMap { $0["queryId"] as? String } ?? []),
      ["query-a", "query-b"]
    )
    let failures = batch?["failures"] as? [[String: Any]]
    XCTAssertEqual(failures?.count, 0)
    XCTAssertEqual(batch?["completedVideoCount"] as? Int, 1)
    XCTAssertEqual(batch?["verifiedVideoCount"] as? Int, 1)
    XCTAssertEqual(
      Set(matches?.compactMap { $0["mediaId"] as? String } ?? []),
      ["video-a"]
    )
    // The two query IDs point at the same video frame. The first candidate
    // creates two prints (full and center crop); the second is fully cached.
    XCTAssertEqual(ThumbnailHandler.testVisionFeaturePrintCount, 6)
    XCTAssertEqual(progressEvents.count, 1)
    XCTAssertEqual(progressEvents.first?["requestId"] as? String, "batch-lifecycle")
    XCTAssertEqual(progressEvents.first?["mediaId"] as? String, "video-a")

    let ended = expectation(description: "Vision session ended")
    handler.handle(
      FlutterMethodCall(
        methodName: "endVisionSession",
        arguments: ["sessionId": "session-lifecycle"]
      )
    ) { response in
      XCTAssertNil(response)
      ended.fulfill()
    }
    wait(for: [ended], timeout: 2)
  }

  func testVisionCancellationCancelsRegisteredGeneratorWorkThroughParent() {
    let parent = VisionCancellationToken()
    let child = VisionCancellationToken(parent: parent)
    var cancellationCount = 0
    child.register { cancellationCount += 1 }

    parent.cancel()

    XCTAssertTrue(child.isCancelled)
    XCTAssertEqual(cancellationCount, 1)
    XCTAssertThrowsError(try child.checkCancelled())
  }

  func testVisionCancellationIsIdempotentWhenParentAndChildCancelConcurrently() {
    let parent = VisionCancellationToken()
    let child = VisionCancellationToken(parent: parent)
    let countLock = NSLock()
    var cancellationCount = 0
    child.register {
      countLock.lock()
      cancellationCount += 1
      countLock.unlock()
    }

    DispatchQueue.concurrentPerform(iterations: 32) { index in
      if index.isMultiple(of: 2) {
        child.cancel()
      } else {
        parent.cancel()
      }
    }
    child.cancel()
    parent.cancel()

    XCTAssertTrue(parent.isCancelled)
    XCTAssertTrue(child.isCancelled)
    XCTAssertEqual(cancellationCount, 1)
    XCTAssertThrowsError(try child.checkCancelled())
  }

  private struct VideoFixture {
    let url: URL
  }

  private struct TransferFileMetadata {
    let size: Int
    let modifiedEpochMs: Int
    let mediaId: String
  }

  private func makeTransferTestDirectory() throws -> URL {
    let directory = FileManager.default.temporaryDirectory
      .appendingPathComponent("people-transfer-test-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(
      at: directory,
      withIntermediateDirectories: true
    )
    return directory
  }

  private func waitForTransfer(
    method: String,
    arguments: [String: Any],
    timeout: TimeInterval = 20
  ) -> Any? {
    let completed = expectation(description: "\(method) completed")
    let handler = BookmarkHandler(
      accessRegistry: SecurityScopedAccessRegistry(logWarning: { _ in })
    )
    var response: Any?
    handler.handle(
      FlutterMethodCall(methodName: method, arguments: arguments)
    ) { value in
      response = value
      completed.fulfill()
    }
    wait(for: [completed], timeout: timeout)
    return response
  }

  private func readTransferReceipt(at url: URL) throws -> [String: Any] {
    let data = try Data(contentsOf: url)
    return try XCTUnwrap(
      try JSONSerialization.jsonObject(with: data) as? [String: Any]
    )
  }

  private func fileMetadata(at url: URL) throws -> TransferFileMetadata {
    let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
    let modified = try XCTUnwrap(attributes[.modificationDate] as? Date)
    let size = (attributes[.size] as? NSNumber)?.intValue ?? 0
    let modifiedEpochMs = Int(modified.timeIntervalSince1970 * 1000)
    let identity = "\(size)_\(modifiedEpochMs)_\(url.lastPathComponent)"
    let mediaId = SHA256.hash(data: Data(identity.utf8))
      .map { String(format: "%02x", $0) }
      .joined()
    return TransferFileMetadata(
      size: size,
      modifiedEpochMs: modifiedEpochMs,
      mediaId: mediaId
    )
  }

  private func makeVideoFixture(
    colors: [(UInt8, UInt8, UInt8)]
  ) throws -> VideoFixture {
    let url = FileManager.default.temporaryDirectory
      .appendingPathComponent(UUID().uuidString)
      .appendingPathExtension("mov")
    let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
    let width = 128
    let height = 96
    let input = AVAssetWriterInput(
      mediaType: .video,
      outputSettings: [
        AVVideoCodecKey: AVVideoCodecType.h264,
        AVVideoWidthKey: width,
        AVVideoHeightKey: height,
      ]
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
    for (index, color) in colors.enumerated() {
      guard let pixelBuffer = makePixelBuffer(
        width: width,
        height: height,
        color: color
      ) else {
        XCTFail("Could not allocate a test pixel buffer")
        continue
      }
      while !input.isReadyForMoreMediaData {
        RunLoop.current.run(until: Date().addingTimeInterval(0.01))
      }
      XCTAssertTrue(
        adaptor.append(
          pixelBuffer,
          withPresentationTime: CMTime(value: Int64(index), timescale: 30)
        )
      )
    }
    input.markAsFinished()
    let finished = expectation(description: "video writer finished")
    writer.finishWriting { finished.fulfill() }
    wait(for: [finished], timeout: 10)
    XCTAssertEqual(
      writer.status,
      .completed,
      writer.error?.localizedDescription ?? ""
    )
    return VideoFixture(url: url)
  }

  private func makePNGFixture(
    color: (UInt8, UInt8, UInt8),
    width: Int = 128,
    height: Int = 96
  ) throws -> URL {
    let pixelBuffer = try XCTUnwrap(
      makePixelBuffer(width: width, height: height, color: color)
    )
    let image = try XCTUnwrap(
      CIContext().createCGImage(
        CIImage(cvPixelBuffer: pixelBuffer),
        from: CGRect(x: 0, y: 0, width: width, height: height)
      )
    )
    let url = FileManager.default.temporaryDirectory
      .appendingPathComponent(UUID().uuidString)
      .appendingPathExtension("png")
    guard let destination = CGImageDestinationCreateWithURL(
      url as CFURL,
      "public.png" as CFString,
      1,
      nil
    ) else {
      throw NSError(domain: "RunnerTests", code: 1)
    }
    CGImageDestinationAddImage(destination, image, nil)
    guard CGImageDestinationFinalize(destination) else {
      throw NSError(domain: "RunnerTests", code: 2)
    }
    return url
  }

  private func makePixelBuffer(
    width: Int,
    height: Int,
    color: (UInt8, UInt8, UInt8)
  ) -> CVPixelBuffer? {
    var pixelBuffer: CVPixelBuffer?
    let status = CVPixelBufferCreate(
      kCFAllocatorDefault,
      width,
      height,
      kCVPixelFormatType_32BGRA,
      nil,
      &pixelBuffer
    )
    guard status == kCVReturnSuccess, let pixelBuffer else { return nil }
    CVPixelBufferLockBaseAddress(pixelBuffer, [])
    defer { CVPixelBufferUnlockBaseAddress(pixelBuffer, []) }
    guard let baseAddress = CVPixelBufferGetBaseAddress(pixelBuffer) else {
      return nil
    }
    let bytesPerRow = CVPixelBufferGetBytesPerRow(pixelBuffer)
    let bytes = baseAddress.assumingMemoryBound(to: UInt8.self)
    for row in 0..<height {
      for column in 0..<width {
        let offset = row * bytesPerRow + column * 4
        let horizontal = column * 255 / max(width - 1, 1)
        let vertical = row * 255 / max(height - 1, 1)
        let checker = ((row / 12) + (column / 12)).isMultiple(of: 2)
          ? 32
          : 0
        let intensity: Int
        if color.0 >= color.1 && color.0 >= color.2 {
          intensity = min(horizontal + checker, 255)
        } else if color.1 >= color.0 && color.1 >= color.2 {
          intensity = min((horizontal + vertical) / 2 + checker, 255)
        } else {
          intensity = min(vertical + checker, 255)
        }
        bytes[offset] = UInt8(Int(color.2) * intensity / 255)
        bytes[offset + 1] = UInt8(Int(color.1) * intensity / 255)
        bytes[offset + 2] = UInt8(Int(color.0) * intensity / 255)
        bytes[offset + 3] = 255
      }
    }
    return pixelBuffer
  }
}
