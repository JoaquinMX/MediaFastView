import CoreGraphics
import Darwin
import FlutterMacOS
import Foundation
import ImageIO
import XCTest

@testable import media_fast_view

private let peopleModelVersion =
  "opencv-4.13.0-yunet-2023mar-sface-2021dec-v1"

private enum DerivedPhotoKind: Equatable {
  case mirrored
  case exifRotated
  case smallLowDetail
}

private final class TestSecurityScopedResource: SecurityScopedResource {
  init(path: String) {
    self.path = path
  }

  let path: String
  private let lock = NSLock()
  private var started = false
  private var stopped = false

  var didStart: Bool {
    lock.lock()
    defer { lock.unlock() }
    return started
  }

  var didStop: Bool {
    lock.lock()
    defer { lock.unlock() }
    return stopped
  }

  func startAccessingSecurityScopedResource() -> Bool {
    lock.lock()
    started = true
    lock.unlock()
    return true
  }

  func stopAccessingSecurityScopedResource() {
    lock.lock()
    stopped = true
    lock.unlock()
  }
}

private final class PhysicalFootprintMonitor {
  init(initialFootprint: UInt64) {
    let queue = DispatchQueue(
      label: "PeopleAnalysisNativeTests.footprint-monitor",
      qos: .userInitiated
    )
    sampleQueue = queue
    maximum = initialFootprint
    timer = DispatchSource.makeTimerSource(queue: queue)
    timer.schedule(deadline: .now(), repeating: .milliseconds(2))
    timer.setEventHandler { [weak self] in
      guard let value = Self.readPhysicalFootprintForTests() else {
        return
      }
      self?.record(value)
    }
    timer.resume()
  }

  private let sampleQueue: DispatchQueue
  private let timer: DispatchSourceTimer
  private let lock = NSLock()
  private var maximum: UInt64

  deinit {
    timer.cancel()
  }

  func finish() -> UInt64 {
    timer.cancel()
    sampleQueue.sync {}
    lock.lock()
    defer { lock.unlock() }
    return maximum
  }

  private func record(_ value: UInt64) {
    lock.lock()
    maximum = max(maximum, value)
    lock.unlock()
  }

  fileprivate static func readPhysicalFootprintForTests() -> UInt64? {
    var vmInfo = task_vm_info_data_t()
    let wordCount =
      MemoryLayout<task_vm_info_data_t>.size
      / MemoryLayout<integer_t>.size
    var count = mach_msg_type_number_t(wordCount)
    let result = withUnsafeMutablePointer(to: &vmInfo) { infoPointer in
      infoPointer.withMemoryRebound(
        to: integer_t.self,
        capacity: Int(count)
      ) { taskInfo in
        task_info(
          mach_task_self_,
          task_flavor_t(TASK_VM_INFO),
          taskInfo,
          &count
        )
      }
    }
    return result == KERN_SUCCESS ? vmInfo.phys_footprint : nil
  }
}

final class PeopleAnalysisNativeTests: XCTestCase {
  func testBundledOfflineModelsAnalyzeRedistributablePhoto() throws {
    let engine = try makeEngine()
    let fixtureURL = try XCTUnwrap(
      Bundle(for: type(of: self)).url(
        forResource: "largest_selfie",
        withExtension: "jpg"
      )
    )
    let payload = try XCTUnwrap(
      try engine.analyzeImage(
        withArguments: [
          "requestId": "fixture-evaluation",
          "assetId": "fixture-asset",
          "mediaId": "fixture-media",
          "revision": try physicalRevision(for: fixtureURL),
          "path": fixtureURL.path,
        ],
        cancellationCheck: { false }
      )
    )

    XCTAssertEqual(payload["modelVersion"] as? String, peopleModelVersion)
    XCTAssertEqual(payload["requestId"] as? String, "fixture-evaluation")
    let width = try XCTUnwrap(payload["sourceWidth"] as? Int)
    let height = try XCTUnwrap(payload["sourceHeight"] as? Int)
    XCTAssertGreaterThan(width, 0)
    XCTAssertGreaterThan(height, 0)
    XCTAssertLessThanOrEqual(max(width, height), 2048)

    let faces = try XCTUnwrap(payload["faces"] as? [[String: Any]])
    XCTAssertFalse(faces.isEmpty, "The licensed YuNet example photo should contain faces.")
    for face in faces {
      XCTAssertEqual((face["landmarks"] as? [[String: Double]])?.count, 5)
      XCTAssertGreaterThanOrEqual(face["confidence"] as? Double ?? 0, 0.90)
      if let descriptor = face["descriptor"] as? [Double] {
        XCTAssertEqual(descriptor.count, 128)
        let norm = sqrt(descriptor.reduce(0.0) { $0 + $1 * $1 })
        XCTAssertEqual(norm, 1.0, accuracy: 0.001)
      }
    }
    XCTAssertTrue(faces.contains { ($0["descriptor"] as? [Double])?.count == 128 })
  }

  func testWorkingImageAnalysisFootprintStaysWithin512MiB() throws {
    let engine = try makeEngine()
    let fixtureURL = try XCTUnwrap(
      Bundle(for: type(of: self)).url(
        forResource: "largest_selfie",
        withExtension: "jpg"
      )
    )
    let baseline = try physicalFootprintBytes()
    _ = try engine.analyzeImage(
      withArguments: [
        "requestId": "memory-evaluation",
        "assetId": "fixture-asset",
        "mediaId": "fixture-media",
        "revision": try physicalRevision(for: fixtureURL),
        "path": fixtureURL.path,
      ],
      cancellationCheck: { false }
    )
    let footprint = try physicalFootprintBytes()
    let delta = footprint > baseline ? footprint - baseline : 0
    let measuredMiB = Double(delta) / 1_048_576
    print("PEOPLE_ANALYSIS_MEMORY additional_physical_footprint_mib=\(measuredMiB)")
    XCTAssertLessThanOrEqual(
      delta,
      512 * 1_048_576,
      "A 2048-pixel ImageIO working image and both bundled models must stay within the 512 MiB analysis budget."
    )
  }

  func testNoFaceIsSuccessfulAndCancellationIsDistinct() throws {
    let engine = try makeEngine()
    let blankImageURL = try makeBlankImage()
    defer { try? FileManager.default.removeItem(at: blankImageURL) }

    let payload = try XCTUnwrap(
      try engine.analyzeImage(
        withArguments: [
          "requestId": "blank",
          "path": blankImageURL.path,
          "revision": try physicalRevision(for: blankImageURL),
        ],
        cancellationCheck: { false }
      )
    )
    XCTAssertEqual((payload["faces"] as? [Any])?.count, 0)

    XCTAssertThrowsError(
      try engine.analyzeImage(
        withArguments: [
          "requestId": "cancelled",
          "path": blankImageURL.path,
          "revision": try physicalRevision(for: blankImageURL),
        ],
        cancellationCheck: { true }
      )
    ) { error in
      XCTAssertEqual((error as NSError).userInfo["peopleCode"] as? String, "cancelled")
    }

    var cancellationCheckCount = 0
    XCTAssertThrowsError(
      try engine.analyzeImage(
        withArguments: [
          "requestId": "cancelled-after-detection",
          "path": blankImageURL.path,
          "revision": try physicalRevision(for: blankImageURL),
        ],
        cancellationCheck: {
          cancellationCheckCount += 1
          return cancellationCheckCount >= 3
        }
      )
    ) { error in
      XCTAssertEqual((error as NSError).userInfo["peopleCode"] as? String, "cancelled")
    }
    XCTAssertGreaterThanOrEqual(cancellationCheckCount, 3)
  }

  func testStalePhysicalPhotoRevisionIsRejected() throws {
    let engine = try makeEngine()
    let fixtureURL = try XCTUnwrap(
      Bundle(for: type(of: self)).url(
        forResource: "largest_selfie",
        withExtension: "jpg"
      )
    )
    XCTAssertThrowsError(
      try engine.analyzeImage(
        withArguments: [
          "requestId": "stale-source",
          "path": fixtureURL.path,
          "revision": "0_0",
        ],
        cancellationCheck: { false }
      )
    ) { error in
      XCTAssertEqual((error as NSError).userInfo["peopleCode"] as? String, "source_changed")
    }
  }

  func testUnavailablePhotoIsNotMisreportedAsAStaleRevision() throws {
    let engine = try makeEngine()
    let missingURL = FileManager.default.temporaryDirectory
      .appendingPathComponent("missing-people-source-\(UUID().uuidString).jpg")
    XCTAssertThrowsError(
      try engine.analyzeImage(
        withArguments: [
          "requestId": "unavailable-source",
          "path": missingURL.path,
          "revision": "1_1",
        ],
        cancellationCheck: { false }
      )
    ) { error in
      XCTAssertEqual((error as NSError).userInfo["peopleCode"] as? String, "source_unavailable")
    }
  }

  func testPhotoChangedDuringInferenceIsRejectedBeforeReturningPayload() throws {
    let engine = try makeEngine()
    let fixtureURL = try XCTUnwrap(
      Bundle(for: type(of: self)).url(
        forResource: "largest_selfie",
        withExtension: "jpg"
      )
    )
    let mutablePhoto = FileManager.default.temporaryDirectory
      .appendingPathComponent("people-changing-source-\(UUID().uuidString).jpg")
    try FileManager.default.copyItem(at: fixtureURL, to: mutablePhoto)
    defer { try? FileManager.default.removeItem(at: mutablePhoto) }
    let revision = try physicalRevision(for: mutablePhoto)
    var cancellationCheckCount = 0

    XCTAssertThrowsError(
      try engine.analyzeImage(
        withArguments: [
          "requestId": "changed-during-inference",
          "path": mutablePhoto.path,
          "revision": revision,
        ],
        cancellationCheck: {
          cancellationCheckCount += 1
          if cancellationCheckCount == 2 {
            try? Data([0, 1, 2]).write(to: mutablePhoto)
          }
          return false
        }
      )
    ) { error in
      XCTAssertEqual((error as NSError).userInfo["peopleCode"] as? String, "source_changed")
    }
    XCTAssertGreaterThanOrEqual(cancellationCheckCount, 2)
  }

  func testMissingModelsReportUnsupportedAndFailWithoutNetworkFallback() throws {
    let missingDirectory = FileManager.default.temporaryDirectory
      .appendingPathComponent("missing-people-models-\(UUID().uuidString)")
    let engine = PeopleAnalysisEngine(modelDirectory: missingDirectory.path)
    XCTAssertEqual(engine.capabilities()["supported"] as? Bool, false)
    let fixtureURL = try XCTUnwrap(
      Bundle(for: type(of: self)).url(
        forResource: "largest_selfie",
        withExtension: "jpg"
      )
    )

    XCTAssertThrowsError(
      try engine.analyzeImage(
        withArguments: [
          "requestId": "models-missing",
          "path": fixtureURL.path,
          "revision": try physicalRevision(for: fixtureURL),
        ],
        cancellationCheck: { false }
      )
    ) { error in
      XCTAssertEqual((error as NSError).userInfo["peopleCode"] as? String, "models_unavailable")
    }
  }

  func testHandlerCancellationDuringBookmarkResolutionReleasesScope() throws {
    let fixtureURL = try XCTUnwrap(
      Bundle(for: type(of: self)).url(
        forResource: "largest_selfie",
        withExtension: "jpg"
      )
    )
    let resolverEntered = DispatchSemaphore(value: 0)
    let continueResolution = DispatchSemaphore(value: 0)
    let resource = TestSecurityScopedResource(path: fixtureURL.path)
    let registry = SecurityScopedAccessRegistry(
      resolver: { _ in
        resolverEntered.signal()
        _ = continueResolution.wait(timeout: .now() + 5)
        return resource
      },
      logWarning: { _ in }
    )
    let handler = PeopleAnalysisHandler(accessRegistry: registry)
    let requestId = "bookmark-cancellation"
    let finished = expectation(description: "analysis resolves as cancelled")
    var analysisError: FlutterError?
    handler.handle(
      FlutterMethodCall(
        methodName: "analyze",
        arguments: [
          "requestId": requestId,
          "path": fixtureURL.path,
          "bookmarkData": Data([1, 2, 3]).base64EncodedString(),
        ]
      ),
      result: { value in
        analysisError = value as? FlutterError
        finished.fulfill()
      }
    )
    XCTAssertEqual(resolverEntered.wait(timeout: .now() + 5), .success)
    handler.handle(
      FlutterMethodCall(methodName: "cancel", arguments: ["requestId": requestId]),
      result: { _ in }
    )
    continueResolution.signal()
    wait(for: [finished], timeout: 5)

    XCTAssertEqual(analysisError?.code, "cancelled")
    XCTAssertTrue(resource.didStart)
    XCTAssertTrue(resource.didStop)
  }

  func testDirectoryBookmarkAnalyzesNestedSelectedPhotoAndBalancesScope() throws {
    let fixtureURL = try XCTUnwrap(
      Bundle(for: type(of: self)).url(
        forResource: "largest_selfie",
        withExtension: "jpg"
      )
    )
    let bookmarkedDirectory = FileManager.default.temporaryDirectory
      .appendingPathComponent("people-directory-bookmark-\(UUID().uuidString)",
                              isDirectory: true)
    try FileManager.default.createDirectory(
      at: bookmarkedDirectory,
      withIntermediateDirectories: true
    )
    defer { try? FileManager.default.removeItem(at: bookmarkedDirectory) }
    let selectedPhoto = bookmarkedDirectory
      .appendingPathComponent("nested", isDirectory: true)
      .appendingPathComponent("licensed-fixture.jpg")
    try FileManager.default.createDirectory(
      at: selectedPhoto.deletingLastPathComponent(),
      withIntermediateDirectories: true
    )
    try FileManager.default.copyItem(at: fixtureURL, to: selectedPhoto)

    let resource = TestSecurityScopedResource(path: bookmarkedDirectory.path)
    let registry = SecurityScopedAccessRegistry(
      resolver: { _ in resource },
      logWarning: { _ in }
    )
    let modelDirectory = try XCTUnwrap(
      Bundle(for: PeopleAnalysisEngine.self).resourceURL?.appendingPathComponent(
        "models",
        isDirectory: true
      )
    )
    let handler = PeopleAnalysisHandler(
      accessRegistry: registry,
      modelDirectory: modelDirectory
    )
    let completed = expectation(description: "nested bookmarked photo analyzed")
    var analysisResult: [String: Any]?
    var analysisError: FlutterError?
    handler.handle(
      FlutterMethodCall(
        methodName: "analyze",
        arguments: [
          "requestId": "directory-bookmark-nested-photo",
          "profileId": "fixture-profile",
          "assetId": "fixture-asset",
          "mediaId": "fixture-media",
          "path": selectedPhoto.path,
          "revision": try physicalRevision(for: selectedPhoto),
          "bookmarkData": Data([7, 8, 9]).base64EncodedString(),
        ]
      ),
      result: { value in
        analysisResult = value as? [String: Any]
        analysisError = value as? FlutterError
        completed.fulfill()
      }
    )
    wait(for: [completed], timeout: 30)

    XCTAssertTrue(
      analysisError == nil,
      "Native folder-bookmark inference failed: \(analysisError?.code ?? "") / \(analysisError?.message ?? "")"
    )
    XCTAssertFalse((analysisResult?["faces"] as? [Any] ?? []).isEmpty)
    XCTAssertTrue(resource.didStart)
    XCTAssertTrue(resource.didStop)
  }

  func testBookmarkPathMismatchStillReleasesAcquiredScope() throws {
    let fixtureURL = try XCTUnwrap(
      Bundle(for: type(of: self)).url(
        forResource: "largest_selfie",
        withExtension: "jpg"
      )
    )
    let bookmarkedDirectory = FileManager.default.temporaryDirectory
      .appendingPathComponent("people-mismatched-bookmark-\(UUID().uuidString)",
                              isDirectory: true)
    try FileManager.default.createDirectory(
      at: bookmarkedDirectory,
      withIntermediateDirectories: true
    )
    defer { try? FileManager.default.removeItem(at: bookmarkedDirectory) }
    let resource = TestSecurityScopedResource(path: bookmarkedDirectory.path)
    let registry = SecurityScopedAccessRegistry(
      resolver: { _ in resource },
      logWarning: { _ in }
    )
    let handler = PeopleAnalysisHandler(
      accessRegistry: registry,
      modelDirectory: Bundle(for: type(of: self)).resourceURL?
        .appendingPathComponent("models", isDirectory: true)
    )
    let completed = expectation(description: "mismatched bookmark is rejected")
    var analysisError: FlutterError?
    handler.handle(
      FlutterMethodCall(
        methodName: "analyze",
        arguments: [
          "requestId": "bookmark-path-mismatch",
          "path": fixtureURL.path,
          "bookmarkData": Data([4, 5, 6]).base64EncodedString(),
        ]
      ),
      result: { value in
        analysisError = value as? FlutterError
        completed.fulfill()
      }
    )
    wait(for: [completed], timeout: 5)

    XCTAssertEqual(analysisError?.code, "bookmark_path_mismatch")
    XCTAssertTrue(resource.didStart)
    XCTAssertTrue(resource.didStop)
  }

  func testMirroredExifOrientedAndSmallPhotosAreHandledByImageIOPolicy() throws {
    let engine = try makeEngine()
    let fixtureURL = try XCTUnwrap(
      Bundle(for: type(of: self)).url(
        forResource: "largest_selfie",
        withExtension: "jpg"
      )
    )
    let mirroredURL = try makeDerivedImage(from: fixtureURL, kind: .mirrored)
    let orientedURL = try makeDerivedImage(from: fixtureURL, kind: .exifRotated)
    let smallURL = try makeDerivedImage(from: fixtureURL, kind: .smallLowDetail)
    defer {
      try? FileManager.default.removeItem(at: mirroredURL)
      try? FileManager.default.removeItem(at: orientedURL)
      try? FileManager.default.removeItem(at: smallURL)
    }

    let original = try analyze(engine: engine, path: fixtureURL.path, requestId: "original")
    let mirrored = try analyze(engine: engine, path: mirroredURL.path, requestId: "mirror")
    XCTAssertFalse((mirrored["faces"] as? [Any] ?? []).isEmpty)

    let oriented = try analyze(engine: engine, path: orientedURL.path, requestId: "oriented")
    XCTAssertEqual(oriented["sourceWidth"] as? Int, original["sourceWidth"] as? Int)
    XCTAssertEqual(oriented["sourceHeight"] as? Int, original["sourceHeight"] as? Int)
    XCTAssertLessThanOrEqual(
      max(
        oriented["sourceWidth"] as? Int ?? 0,
        oriented["sourceHeight"] as? Int ?? 0
      ), 2048)

    let small = try analyze(engine: engine, path: smallURL.path, requestId: "small-low-detail")
    let width = Double(try XCTUnwrap(small["sourceWidth"] as? Int))
    let height = Double(try XCTUnwrap(small["sourceHeight"] as? Int))
    for face in try XCTUnwrap(small["faces"] as? [[String: Any]]) {
      let bounds = try XCTUnwrap(face["bounds"] as? [String: Double])
      let faceWidth = (bounds["width"] ?? 0) * width
      let faceHeight = (bounds["height"] ?? 0) * height
      if faceWidth < 40 || faceHeight < 40 {
        XCTAssertTrue(face["descriptor"] is NSNull)
      }
    }

    let originalDescriptors = descriptorVectors(from: original)
    let mirroredDescriptors = descriptorVectors(from: mirrored)
    let orientedDescriptors = descriptorVectors(from: oriented)
    XCTAssertFalse(orientedDescriptors.isEmpty)
    let withinPhotoSimilarities = originalDescriptors.indices.flatMap { left in
      originalDescriptors.indices.compactMap { right in
        left < right
          ? cosineSimilarity(originalDescriptors[left], originalDescriptors[right])
          : nil
      }
    }
    let mirrorBestMatches = originalDescriptors.compactMap { descriptor in
      mirroredDescriptors.map { cosineSimilarity(descriptor, $0) }.max()
    }
    let orientationBestMatches = originalDescriptors.compactMap { descriptor in
      orientedDescriptors.map { cosineSimilarity(descriptor, $0) }.max()
    }
    XCTAssertGreaterThan(
      orientationBestMatches.max() ?? -1,
      0.55,
      "The upright-equivalent EXIF photo should retain at least one same-face candidate."
    )
    let evaluation: [String: Any] = [
      "fixture": "largest_selfie.jpg (redistributable test fixture)",
      "originalGroupableDescriptorCount": originalDescriptors.count,
      "mirroredGroupableDescriptorCount": mirroredDescriptors.count,
      "exifRotatedGroupableDescriptorCount": orientedDescriptors.count,
      "distinctOriginalPairwiseCosineRange": similarityRange(withinPhotoSimilarities),
      "originalToMirrorBestMatchCosineRange": similarityRange(mirrorBestMatches),
      "uprightEquivalentExifRotationBestMatchCosineRange": similarityRange(orientationBestMatches),
      "interpretation": "Observed fixture similarities only; not calibrated probabilities or identity accuracy.",
    ]
    if let json = try? JSONSerialization.data(withJSONObject: evaluation),
      let line = String(data: json, encoding: .utf8)
    {
      print("PEOPLE_DESCRIPTOR_FIXTURE_EVALUATION \(line)")
    }
  }

  func testCaptionIdentifiedNASAViewsMeasureCandidateGroupingSignals() throws {
    let engine = try makeEngine()
    let collinsPortrait = try analyze(
      engine: engine,
      path: evaluationFixture(named: "eileen_collins_s99-00858").path,
      requestId: "nasa-collins-portrait"
    )
    let collinsSecondView = try analyze(
      engine: engine,
      path: evaluationFixture(named: "eileen_collins_ksc-97pc793").path,
      requestId: "nasa-collins-second-view"
    )
    let colemanPortrait = try analyze(
      engine: engine,
      path: evaluationFixture(named: "catherine_coleman_s99-03805").path,
      requestId: "nasa-coleman-portrait"
    )
    let crewPhoto = try analyze(
      engine: engine,
      path: evaluationFixture(named: "sts063_crew_9414225").path,
      requestId: "nasa-sts063-crew"
    )
    let firstViewDescriptors = descriptorVectors(from: collinsPortrait)
    let secondViewDescriptors = descriptorVectors(from: collinsSecondView)
    let differentPersonDescriptors = descriptorVectors(from: colemanPortrait)
    let crewDescriptors = descriptorVectors(from: crewPhoto)
    XCTAssertFalse(firstViewDescriptors.isEmpty, "The captioned Collins portrait needs a groupable detection.")
    XCTAssertFalse(secondViewDescriptors.isEmpty, "The second captioned Collins view needs a groupable detection.")
    XCTAssertFalse(differentPersonDescriptors.isEmpty, "The captioned Coleman portrait needs a groupable detection.")
    XCTAssertGreaterThanOrEqual(crewDescriptors.count, 2, "The crew fixture must exercise multiple people.")

    let sameIdentitySimilarities = firstViewDescriptors.flatMap { first in
      secondViewDescriptors.map { second in cosineSimilarity(first, second) }
    }
    let differentPersonSimilarities = firstViewDescriptors.flatMap { first in
      differentPersonDescriptors.map { other in cosineSimilarity(first, other) }
    }
    let crewPairSimilarities = crewDescriptors.indices.flatMap { left in
      crewDescriptors.indices.compactMap { right in
        left < right ? cosineSimilarity(crewDescriptors[left], crewDescriptors[right]) : nil
      }
    }
    let sameIdentityBest = try XCTUnwrap(sameIdentitySimilarities.max())
    let differentPersonBest = try XCTUnwrap(differentPersonSimilarities.max())
    XCTAssertTrue(
      (firstViewDescriptors + secondViewDescriptors + differentPersonDescriptors + crewDescriptors)
        .allSatisfy { descriptor in
          descriptor.count == 128 &&
            abs(descriptor.reduce(0) { $0 + $1 * $1 } - 1) <= 0.02
        }
    )

    let evaluation: [String: Any] = [
      "fixtures": "NASA-captioned test-only portraits and STS-63 crew",
      "faceDetectorThreshold": 0.90,
      "faceNmsThreshold": 0.30,
      "minimumGroupableFaceDimensionPixels": 40,
      "candidateAutoGroupingCosine": 0.55,
      "candidateSuggestionCosine": 0.363,
      "sameCaptionedPersonBestCosine": sameIdentityBest,
      "differentCaptionedPersonBestCosine": differentPersonBest,
      "crewGroupableFaceCount": crewDescriptors.count,
      "crewDistinctFacePairwiseCosineRange": similarityRange(crewPairSimilarities),
      "samePersonAtAutoCutoff": sameIdentityBest >= 0.55,
      "samePersonAtSuggestionCutoff": sameIdentityBest >= 0.363,
      "differentPersonBelowAutoCutoff": differentPersonBest < 0.55,
      "interpretation": "Small caption-identified fixture set; candidate cutoffs are starting points, not calibrated accuracy or probabilities.",
    ]
    let attachmentData = try JSONSerialization.data(
      withJSONObject: evaluation,
      options: [.prettyPrinted, .sortedKeys]
    )
    let attachment = XCTAttachment(data: attachmentData, uniformTypeIdentifier: "public.json")
    attachment.name = "Caption-identified People candidate signals"
    attachment.lifetime = .keepAlways
    add(attachment)
    if let line = String(data: attachmentData, encoding: .utf8) {
      print("PEOPLE_CAPTION_FIXTURE_EVALUATION \(line)")
    }
  }

  func testIndexExactRerankReplacementAndCorruptGraphRebuild() throws {
    let engine = try makeEngine()
    let directory = try makeIndexDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let query = normalizedVector(first: 1, second: 0)
    let orthogonal = normalizedVector(first: 0, second: 1)
    let slightlyRotated = normalizedVector(first: 0.98, second: 0.2)
    let arguments: [String: Any] = [
      "directory": directory.path,
      "shardId": "shard_a",
      "modelVersion": peopleModelVersion,
      "entries": [
        ["faceId": "face-a"],
        ["faceId": "face-b"],
        ["faceId": "face-c"],
      ],
      "vectors": packedVectors([query, orthogonal, slightlyRotated]),
    ]
    let metadata = try XCTUnwrap(try engine.replaceIndexShard(withArguments: arguments))
    XCTAssertEqual(metadata["entryCount"] as? Int, 3)
    XCTAssertEqual(metadata["modelVersion"] as? String, peopleModelVersion)
    XCTAssertNotNil(metadata["contentHash"] as? String)

    var result = try XCTUnwrap(
      try engine.searchIndex(
        withArguments: [
          "directory": directory.path,
          "modelVersion": peopleModelVersion,
          "queryIds": ["query-a"],
          "vectors": packedVectors([query]),
          "limit": 2,
        ]
      )
    )
    var neighbors = result
    XCTAssertEqual(neighbors.first?["faceId"] as? String, "face-a")
    XCTAssertEqual(neighbors.first?["cosineSimilarity"] as? Double ?? 0, 1, accuracy: 0.0001)
    XCTAssertEqual(neighbors.count, 2)

    let graphURL = try XCTUnwrap(
      FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
        .first(where: { $0.pathExtension == "hnsw" })
    )
    try Data([0, 1, 2, 3]).write(to: graphURL, options: .atomic)
    result = try XCTUnwrap(
      try engine.searchIndex(
        withArguments: [
          "directory": directory.path,
          "modelVersion": peopleModelVersion,
          "queryIds": ["query-a"],
          "vectors": packedVectors([query]),
          "limit": 1,
        ]
      )
    )
    neighbors = result
    XCTAssertEqual(neighbors.first?["faceId"] as? String, "face-a")

    let replacement = try XCTUnwrap(
      try engine.replaceIndexShard(
        withArguments: [
          "directory": directory.path,
          "shardId": "shard_a",
          "modelVersion": peopleModelVersion,
          "entries": [["faceId": "face-new"]],
          "vectors": packedVectors([orthogonal]),
        ]
      )
    )
    XCTAssertEqual(replacement["entryCount"] as? Int, 1)
    let afterReplace = try XCTUnwrap(
      try engine.searchIndex(
        withArguments: [
          "directory": directory.path,
          "modelVersion": peopleModelVersion,
          "queryIds": ["query-a"],
          "vectors": packedVectors([query]),
          "limit": 50,
        ]
      )
    )
    XCTAssertEqual(afterReplace.first?["faceId"] as? String, "face-new")
    XCTAssertEqual(afterReplace.first?["cosineSimilarity"] as? Double ?? 0, 0, accuracy: 0.0001)

    let fixtureURL = try XCTUnwrap(
      Bundle(for: type(of: self)).url(
        forResource: "largest_selfie",
        withExtension: "jpg"
      )
    )
    let beforeIndexMaintenance = try analyze(
      engine: engine,
      path: fixtureURL.path,
      requestId: "models-before-index-maintenance"
    )
    XCTAssertFalse((beforeIndexMaintenance["faces"] as? [Any] ?? []).isEmpty)
    _ = try engine.replaceIndexShard(withArguments: arguments)
    let afterIndexMaintenance = try analyze(
      engine: engine,
      path: fixtureURL.path,
      requestId: "models-reloaded-after-index-maintenance"
    )
    XCTAssertFalse((afterIndexMaintenance["faces"] as? [Any] ?? []).isEmpty)
  }

  func testSmallShardsMergeExactTopNeighborsGlobally() throws {
    let engine = try makeEngine()
    let directory = try makeIndexDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let query = normalizedVector(first: 1, second: 0)
    let expected = ["anchor-0", "anchor-1", "anchor-2", "anchor-3"]

    for shardIndex in 0..<4 {
      let angle = Double(shardIndex + 1) * 0.1
      let nearest = normalizedVector(first: cos(angle), second: sin(angle))
      let distractor = normalizedVector(first: -0.5, second: 0.5)
      let metadata = try XCTUnwrap(
        try engine.replaceIndexShard(
          withArguments: [
            "directory": directory.path,
            "shardId": "shard_\(shardIndex)",
            "modelVersion": peopleModelVersion,
            "entries": [
              ["faceId": "anchor-\(shardIndex)"],
              ["faceId": "near-\(shardIndex)"],
              ["faceId": "distractor-\(shardIndex)"],
            ],
            "vectors": packedVectors([query, nearest, distractor]),
          ]
        )
      )
      XCTAssertEqual(metadata["entryCount"] as? Int, 3)
    }

    let results = try XCTUnwrap(
      try engine.searchIndex(
        withArguments: [
          "directory": directory.path,
          "modelVersion": peopleModelVersion,
          "queryIds": ["global-query"],
          "vectors": packedVectors([query]),
          "limit": 4,
        ]
      )
    )
    XCTAssertEqual(results.compactMap { $0["faceId"] as? String }, expected)
    let similarities = results.compactMap {
      $0["cosineSimilarity"] as? Double
    }
    XCTAssertEqual(similarities.count, 4)
    XCTAssertTrue(
      zip(similarities, similarities.dropFirst()).allSatisfy { pair in
        pair.0 >= pair.1
      }
    )
  }

  func testIncompatibleShardModelDimensionAndFormatMetadataRequireRebuild() throws {
    let engine = try makeEngine()
    let invalidations: [(key: String, value: Any)] = [
      ("modelVersion", "different-model-recipe"),
      ("descriptorDimension", 256),
      ("formatVersion", 99),
    ]
    let vector = normalizedVector(first: 1, second: 0)

    for (index, invalidation) in invalidations.enumerated() {
      let directory = try makeIndexDirectory()
      defer { try? FileManager.default.removeItem(at: directory) }
      _ = try engine.replaceIndexShard(
        withArguments: [
          "directory": directory.path,
          "shardId": "shard_\(index)",
          "modelVersion": peopleModelVersion,
          "entries": [["faceId": "face_\(index)"]],
          "vectors": packedVectors([vector]),
        ]
      )
      let metadataURL = directory
        .appendingPathComponent("shard_\(index).metadata.json")
      var metadata = try XCTUnwrap(
        try JSONSerialization.jsonObject(with: Data(contentsOf: metadataURL))
          as? [String: Any]
      )
      metadata[invalidation.key] = invalidation.value
      try JSONSerialization.data(withJSONObject: metadata)
        .write(to: metadataURL, options: .atomic)

      XCTAssertThrowsError(
        try engine.searchIndex(
          withArguments: [
            "directory": directory.path,
            "modelVersion": peopleModelVersion,
            "queryIds": ["query"],
            "vectors": packedVectors([vector]),
            "limit": 1,
          ]
        )
      ) { error in
        XCTAssertEqual((error as NSError).userInfo["peopleCode"] as? String, "index_corrupt")
      }
    }
  }

  func testShardAndSearchLimitsAreRejectedBeforeIndexWork() throws {
    let engine = try makeEngine()
    let directory = try makeIndexDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let vector = normalizedVector(first: 1, second: 0)
    let excessiveEntries = Array(repeating: ["faceId": "duplicate"], count: 50001)
    XCTAssertThrowsError(
      try engine.replaceIndexShard(
        withArguments: [
          "directory": directory.path,
          "shardId": "too_large",
          "modelVersion": peopleModelVersion,
          "entries": excessiveEntries,
          "vectors": FlutterStandardTypedData(float32: Data()),
        ]
      )
    ) { error in
      XCTAssertEqual((error as NSError).userInfo["peopleCode"] as? String, "invalid_arguments")
    }

    XCTAssertThrowsError(
      try engine.searchIndex(
        withArguments: [
          "directory": directory.path,
          "modelVersion": peopleModelVersion,
          "queryIds": Array(repeating: "query", count: 129),
          "vectors": packedVectors(Array(repeating: vector, count: 129)),
          "limit": 50,
        ]
      )
    ) { error in
      XCTAssertEqual((error as NSError).userInfo["peopleCode"] as? String, "invalid_arguments")
    }
  }

  func testIndexHandlerRepliesRoundTripThroughMethodCodec() throws {
    let directory = try makeApplicationSupportIndexDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let modelDirectory = try XCTUnwrap(
      Bundle(for: PeopleAnalysisEngine.self).resourceURL?.appendingPathComponent(
        "models",
        isDirectory: true
      )
    )
    let handler = PeopleAnalysisHandler(
      accessRegistry: SecurityScopedAccessRegistry(),
      modelDirectory: modelDirectory
    )

    let emptySearch = try XCTUnwrap(
      codecRoundTripHandlerReply(
        handler,
        method: "searchIndex",
        arguments: [
          "directory": directory.path,
          "modelVersion": peopleModelVersion,
          "queryIds": [String](),
          "vectors": FlutterStandardTypedData(float32: Data()),
          "limit": 50,
        ]
      ) as? [Any]
    )
    XCTAssertTrue(emptySearch.isEmpty)

    let vector = normalizedVector(first: 1, second: 0)
    let metadata = try XCTUnwrap(
      codecRoundTripHandlerReply(
        handler,
        method: "replaceIndexShard",
        arguments: [
          "directory": directory.path,
          "shardId": "codec-shard",
          "modelVersion": peopleModelVersion,
          "entries": [["faceId": "codec-face"]],
          "vectors": packedVectors([vector]),
        ]
      ) as? [String: Any]
    )
    XCTAssertEqual(metadata["shardId"] as? String, "codec-shard")
    XCTAssertEqual(metadata["entryCount"] as? Int, 1)
    XCTAssertEqual((metadata["contentHash"] as? String)?.count, 64)

    let populatedSearch = try XCTUnwrap(
      codecRoundTripHandlerReply(
        handler,
        method: "searchIndex",
        arguments: [
          "directory": directory.path,
          "modelVersion": peopleModelVersion,
          "queryIds": ["codec-query"],
          "vectors": packedVectors([vector]),
          "limit": 1,
        ]
      ) as? [[String: Any]]
    )
    XCTAssertEqual(populatedSearch.first?["faceId"] as? String, "codec-face")

    for _ in 0..<2 {
      let removalReply = codecRoundTripHandlerReply(
        handler,
        method: "removeIndexShard",
        arguments: [
          "directory": directory.path,
          "shardId": "codec-shard",
        ]
      )
      XCTAssertNil(removalReply)
    }

    let malformedSearchReply = codecRoundTripHandlerReply(
      handler,
      method: "searchIndex",
      arguments: [
        "directory": directory.path,
        "modelVersion": peopleModelVersion,
        "queryIds": ["malformed-query"],
        "vectors": FlutterStandardTypedData(float32: Data()),
        "limit": 1,
      ]
    )
    XCTAssertEqual((malformedSearchReply as? FlutterError)?.code, "invalid_arguments")

    let rejectedDirectoryReply = codecRoundTripHandlerReply(
      handler,
      method: "searchIndex",
      arguments: [
        "directory": FileManager.default.temporaryDirectory.path,
        "modelVersion": peopleModelVersion,
        "queryIds": [String](),
        "vectors": FlutterStandardTypedData(float32: Data()),
        "limit": 1,
      ]
    )
    XCTAssertEqual((rejectedDirectoryReply as? FlutterError)?.code, "invalid_arguments")
  }

  func testTwoHundredThousandFaceShardsRemainBoundedAndReturnGlobalTop50() throws {
    let engine = try makeEngine()
    let directory = try makeIndexDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }

    let queryVectors = (0..<128).map { queryIndex in
      deterministicVector(seed: UInt64(queryIndex) &+ 0x51A7_0000)
    }
    let queryIds = (0..<128).map { "query-\($0)" }
    let baseline = try physicalFootprintBytes()
    var peak = baseline
    let footprintMonitor = PhysicalFootprintMonitor(initialFootprint: baseline)
    let buildStart = DispatchTime.now().uptimeNanoseconds

    for shardIndex in 0..<4 {
      var vectors = [[Float]]()
      vectors.reserveCapacity(50_000)
      var entries = [[String: String]]()
      entries.reserveCapacity(50_000)
      for entryIndex in 0..<50_000 {
        let faceId = "face-\(shardIndex)-\(entryIndex)"
        entries.append(["faceId": faceId])
        if entryIndex < queryVectors.count {
          vectors.append(queryVectors[entryIndex])
        } else {
          let seed =
            UInt64(shardIndex) &* 50_000 &+ UInt64(entryIndex)
            &+ 0x200_000
          vectors.append(deterministicVector(seed: seed))
        }
      }

      let started = DispatchTime.now().uptimeNanoseconds
      let metadata = try XCTUnwrap(
        try engine.replaceIndexShard(
          withArguments: [
            "directory": directory.path,
            "shardId": "shard_\(shardIndex)",
            "modelVersion": peopleModelVersion,
            "entries": entries,
            "vectors": packedVectors(vectors),
          ]
        )
      )
      XCTAssertEqual(metadata["entryCount"] as? Int, 50_000)
      peak = max(peak, try physicalFootprintBytes())
      let elapsed =
        Double(DispatchTime.now().uptimeNanoseconds - started)
        / 1_000_000_000
      print("PEOPLE_INDEX_BUILD shard=\(shardIndex) entries=50000 elapsed_s=\(elapsed)")
    }

    let buildSeconds =
      Double(DispatchTime.now().uptimeNanoseconds - buildStart)
      / 1_000_000_000
    let searchStart = DispatchTime.now().uptimeNanoseconds
    let results = try XCTUnwrap(
      try engine.searchIndex(
        withArguments: [
          "directory": directory.path,
          "modelVersion": peopleModelVersion,
          "queryIds": queryIds,
          "vectors": packedVectors(queryVectors),
          "limit": 50,
        ]
      )
    )
    let searchSeconds =
      Double(DispatchTime.now().uptimeNanoseconds - searchStart)
      / 1_000_000_000
    peak = max(peak, try physicalFootprintBytes())
    peak = max(peak, footprintMonitor.finish())

    XCTAssertEqual(results.count, 128 * 50)
    for queryIndex in queryIds.indices {
      let queryNeighbors = results.filter {
        $0["queryId"] as? String == queryIds[queryIndex]
      }
      XCTAssertEqual(queryNeighbors.count, 50)
      let faceIds = queryNeighbors.compactMap { $0["faceId"] as? String }
      XCTAssertEqual(Set(faceIds).count, 50)
      let similarities = queryNeighbors.compactMap {
        $0["cosineSimilarity"] as? Double
      }
      XCTAssertEqual(similarities.count, 50)
      XCTAssertTrue(
        zip(similarities, similarities.dropFirst()).allSatisfy { pair in
          pair.0 >= pair.1
        })
    }

    let additionalBytes = peak > baseline ? peak - baseline : 0
    let peakMiB = Double(additionalBytes) / 1_048_576
    let benchmarkDetails = """
      machine=\(machineModelIdentifier())
      architecture=\(currentArchitecture)
      faces=200000
      shards=4
      shard_limit=50000
      query_batch=128
      neighbors_per_query=50
      hnsw_m=16
      hnsw_ef_construction=200
      hnsw_ef_search=100
      hnsw_random_seed=271828
      build_seconds=\(buildSeconds)
      search_seconds=\(searchSeconds)
      baseline_process_footprint_bytes=\(baseline)
      sampled_peak_process_footprint_bytes=\(peak)
      sampled_peak_additional_physical_footprint_bytes=\(additionalBytes)
      sampled_peak_additional_physical_footprint_mib=\(peakMiB)
      """
    let benchmarkAttachment = XCTAttachment(string: benchmarkDetails)
    benchmarkAttachment.name = "People 200k native index benchmark"
    benchmarkAttachment.lifetime = .keepAlways
    add(benchmarkAttachment)
    print("PEOPLE_INDEX_BENCHMARK \(benchmarkDetails)")
    XCTAssertLessThanOrEqual(
      additionalBytes,
      512 * 1_048_576,
      "The 200k-face/128-query native index benchmark exceeded the 512 MiB footprint budget."
    )
  }

  private func makeEngine() throws -> PeopleAnalysisEngine {
    let appBundle = Bundle(for: PeopleAnalysisEngine.self)
    let modelDirectory = try XCTUnwrap(
      appBundle.resourceURL?.appendingPathComponent("models", isDirectory: true)
    )
    let engine = PeopleAnalysisEngine(modelDirectory: modelDirectory.path)
    XCTAssertEqual(engine.capabilities()["supported"] as? Bool, true)
    return engine
  }

  private func evaluationFixture(named name: String) throws -> URL {
    try XCTUnwrap(
      Bundle(for: type(of: self)).url(forResource: name, withExtension: "jpg"),
      "Missing test-only NASA evaluation fixture \(name).jpg"
    )
  }

  private func makeIndexDirectory() throws -> URL {
    let directory = FileManager.default.temporaryDirectory
      .appendingPathComponent("people-index-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(
      at: directory,
      withIntermediateDirectories: true
    )
    return directory
  }

  private func makeApplicationSupportIndexDirectory() throws -> URL {
    let applicationSupportURL = try FileManager.default.url(
      for: .applicationSupportDirectory,
      in: .userDomainMask,
      appropriateFor: nil,
      create: true
    )
    let directory = applicationSupportURL.appendingPathComponent(
      "PeopleAnalysisNativeTests-\(UUID().uuidString)",
      isDirectory: true
    )
    try FileManager.default.createDirectory(
      at: directory,
      withIntermediateDirectories: true
    )
    return directory
  }

  private func codecRoundTripHandlerReply(
    _ handler: PeopleAnalysisHandler,
    method: String,
    arguments: [String: Any]
  ) -> Any? {
    let completed = expectation(description: "\(method) handler reply")
    var rawReply: Any?
    handler.handle(
      FlutterMethodCall(methodName: method, arguments: arguments),
      result: { value in
        rawReply = value
        completed.fulfill()
      }
    )
    wait(for: [completed], timeout: 30)

    let codec = FlutterStandardMethodCodec.sharedInstance()
    let envelope: Data
    if let flutterError = rawReply as? FlutterError {
      envelope = codec.encodeErrorEnvelope(flutterError)
    } else {
      envelope = codec.encodeSuccessEnvelope(rawReply)
    }
    return codec.decodeEnvelope(envelope)
  }

  private func makeBlankImage() throws -> URL {
    let image = NSImage(size: NSSize(width: 96, height: 96))
    image.lockFocus()
    NSColor.white.setFill()
    NSRect(x: 0, y: 0, width: 96, height: 96).fill()
    image.unlockFocus()
    let tiff = try XCTUnwrap(image.tiffRepresentation)
    let bitmap = try XCTUnwrap(NSBitmapImageRep(data: tiff))
    let data = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
    let url = FileManager.default.temporaryDirectory
      .appendingPathComponent("people-no-face-\(UUID().uuidString).png")
    try data.write(to: url, options: .atomic)
    return url
  }

  private func makeDerivedImage(from sourceURL: URL, kind: DerivedPhotoKind) throws -> URL {
    let source = try XCTUnwrap(CGImageSourceCreateWithURL(sourceURL as CFURL, nil))
    let sourceImage = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
    let targetWidth: Int
    let targetHeight: Int
    if kind == .smallLowDetail {
      targetWidth = 384
      targetHeight = 216
    } else if kind == .exifRotated {
      targetWidth = sourceImage.height
      targetHeight = sourceImage.width
    } else {
      targetWidth = sourceImage.width
      targetHeight = sourceImage.height
    }
    let context = try XCTUnwrap(
      CGContext(
        data: nil,
        width: targetWidth,
        height: targetHeight,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
      )
    )
    if kind == .mirrored {
      context.translateBy(x: CGFloat(targetWidth), y: 0)
      context.scaleBy(x: -1, y: 1)
      context.draw(
        sourceImage,
        in: CGRect(
          x: 0,
          y: 0,
          width: CGFloat(targetWidth),
          height: CGFloat(targetHeight)
        )
      )
    } else if kind == .exifRotated {
      // EXIF orientation 6 rotates raw pixels 90° clockwise for display. Store
      // the counter-rotated raster so the oriented display matches the source.
      context.translateBy(x: CGFloat(targetWidth), y: 0)
      context.rotate(by: .pi / 2)
      context.draw(
        sourceImage,
        in: CGRect(
          x: 0,
          y: 0,
          width: CGFloat(sourceImage.width),
          height: CGFloat(sourceImage.height)
        )
      )
    } else {
      context.draw(
        sourceImage,
        in: CGRect(
          x: 0,
          y: 0,
          width: CGFloat(targetWidth),
          height: CGFloat(targetHeight)
        )
      )
    }
    let outputImage = try XCTUnwrap(context.makeImage())
    let outputURL = FileManager.default.temporaryDirectory
      .appendingPathComponent("people-derived-\(UUID().uuidString).jpg")
    let destination = try XCTUnwrap(
      CGImageDestinationCreateWithURL(
        outputURL as CFURL,
        "public.jpeg" as CFString,
        1,
        nil
      )
    )
    var properties: [CFString: Any] = [:]
    if kind == .exifRotated {
      properties[kCGImagePropertyOrientation] = 6
    }
    if kind == .smallLowDetail {
      properties[kCGImageDestinationLossyCompressionQuality] = 0.15
    }
    CGImageDestinationAddImage(destination, outputImage, properties as CFDictionary)
    guard CGImageDestinationFinalize(destination) else {
      throw NSError(domain: "PeopleAnalysisFixture", code: 1)
    }
    return outputURL
  }

  private func analyze(
    engine: PeopleAnalysisEngine,
    path: String,
    requestId: String
  ) throws -> [String: Any] {
    try XCTUnwrap(
      try engine.analyzeImage(
        withArguments: [
          "requestId": requestId,
          "path": path,
          "revision": try physicalRevision(for: URL(fileURLWithPath: path)),
        ],
        cancellationCheck: { false }
      )
    )
  }

  private func physicalRevision(for url: URL) throws -> String {
    let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
    let size = try XCTUnwrap(attributes[.size] as? NSNumber)
    let modified = try XCTUnwrap(attributes[.modificationDate] as? Date)
    return "\(size.int64Value)_\(Int64(modified.timeIntervalSince1970 * 1000))"
  }

  private func descriptorVectors(from payload: [String: Any]) -> [[Double]] {
    (payload["faces"] as? [[String: Any]] ?? []).compactMap { face in
      face["descriptor"] as? [Double]
    }
  }

  private func cosineSimilarity(_ left: [Double], _ right: [Double]) -> Double {
    guard left.count == right.count, !left.isEmpty else { return .nan }
    return zip(left, right).reduce(0.0) { $0 + $1.0 * $1.1 }
  }

  private func similarityRange(_ values: [Double]) -> [String: Double]? {
    guard let minimum = values.min(), let maximum = values.max() else {
      return nil
    }
    return ["minimum": minimum, "maximum": maximum]
  }

  private func physicalFootprintBytes() throws -> UInt64 {
    guard let footprint = PhysicalFootprintMonitor.readPhysicalFootprintForTests() else {
      throw NSError(
        domain: "PeopleAnalysisMemoryMeasurement",
        code: 1
      )
    }
    return footprint
  }

  private var currentArchitecture: String {
    #if arch(arm64)
      return "arm64"
    #elseif arch(x86_64)
      return "x86_64"
    #else
      return "other"
    #endif
  }

  private func machineModelIdentifier() -> String {
    var requiredSize = 0
    guard sysctlbyname("hw.model", nil, &requiredSize, nil, 0) == 0,
      requiredSize > 0
    else {
      return "unknown"
    }
    var value = [CChar](repeating: 0, count: requiredSize)
    guard sysctlbyname("hw.model", &value, &requiredSize, nil, 0) == 0 else {
      return "unknown"
    }
    return String(cString: value)
  }

  private func normalizedVector(first: Double, second: Double) -> [Float] {
    let length = sqrt(first * first + second * second)
    var vector = Array(repeating: Float.zero, count: 128)
    vector[0] = Float(first / length)
    vector[1] = Float(second / length)
    return vector
  }

  private func deterministicVector(seed: UInt64) -> [Float] {
    var state = seed
    var vector = Array(repeating: Float.zero, count: 128)
    var squaredNorm = 0.0
    for index in vector.indices {
      state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
      let sample = Float(state & 0xffff) / 32_767.5 - 1.0
      vector[index] = sample
      squaredNorm += Double(sample * sample)
    }
    let inverseNorm = Float(1.0 / sqrt(squaredNorm))
    for index in vector.indices {
      vector[index] *= inverseNorm
    }
    return vector
  }

  private func packedVectors(_ vectors: [[Float]]) -> FlutterStandardTypedData {
    let floats = vectors.flatMap { $0 }
    let data = floats.withUnsafeBufferPointer { Data(buffer: $0) }
    return FlutterStandardTypedData(float32: data)
  }
}
