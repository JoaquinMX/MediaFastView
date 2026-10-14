import AVFoundation
import CoreGraphics
import FlutterMacOS
import Foundation
import Vision

/// Implements the native descriptor and semantic classification API for
/// Search for Similar Media.
///
/// Vision's classifier is a general image classifier. Its labels are semantic
/// predictions, not filenames, hashes, or a single mutually-exclusive scene
/// category. The wire recipe identifies the pinned Vision revisions so stored
/// descriptors remain tied to the native generation contract.
final class SimilarMediaHandler: NSObject {
  static let recipeIdentifier =
    "vision-feature-print-revision1+classify-image-revision1-v2"

  private static let maximumVideoFrames = 12
  private static let maximumClassificationResults = 16
  private static let maximumCancellationTombstones = 256
  private static let minimumClassificationConfidence: Float = 0.05
  private static let explicitVideoEndEpsilon: Double = 0.001

  init(accessRegistry: SecurityScopedAccessRegistry) {
    self.accessRegistry = accessRegistry
    super.init()
  }

  private let accessRegistry: SecurityScopedAccessRegistry
  private let workQueue = DispatchQueue(
    label: "com.joaquinmx.media_fast_view.similar-media",
    qos: .utility
  )
  private let taskLock = NSLock()
  private var tasks: [String: VisionCancellationToken] = [:]
  private var cancelledBeforeStart: Set<String> = []

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "describeMedia":
      describeMedia(call, result: result)
    case "compareVisualDescriptors":
      compareVisualDescriptors(call, result: result)
    case "cancelSimilarMedia", "cancel":
      cancelSimilarMedia(call, result: result)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func describeMedia(
    _ call: FlutterMethodCall,
    result: @escaping FlutterResult
  ) {
    guard let arguments = call.arguments as? [String: Any],
          let requestId = arguments["requestId"] as? String,
          !requestId.isEmpty,
          let path = arguments["path"] as? String,
          !path.isEmpty,
          let mediaType = arguments["mediaType"] as? String,
          mediaType == "image" || mediaType == "video" else {
      result(Self.invalidArgumentsError(
        message: "requestId, path, and mediaType (image or video) are required"
      ))
      return
    }

    guard let task = beginTask(requestId: requestId) else {
      result(Self.cancelledError())
      return
    }
    let bookmarkData = arguments["bookmarkData"] as? String
    let timestampMilliseconds = Self.optionalInteger(arguments["timestampMs"])
    workQueue.async { [weak self] in
      guard let self else { return }
      defer { self.endTask(requestId: requestId, task: task) }
      do {
        try task.checkCancelled()
        let payload = try self.describe(
          requestId: requestId,
          path: path,
          bookmarkData: bookmarkData,
          mediaType: mediaType,
          timestampMilliseconds: timestampMilliseconds,
          cancellation: task
        )
        try task.checkCancelled()
        self.finish(result, payload: payload)
      } catch {
        if task.isCancelled {
          self.finish(result, error: Self.cancelledError())
        } else {
          self.finish(result, error: Self.flutterError(for: error))
        }
      }
    }
  }

  private func describe(
    requestId: String,
    path: String,
    bookmarkData: String?,
    mediaType: String,
    timestampMilliseconds: Int?,
    cancellation: VisionCancellationToken
  ) throws -> [String: Any] {
    let acquiredBookmark: String?
    if let bookmarkData, !bookmarkData.isEmpty {
      do {
        _ = try accessRegistry.acquire(bookmarkData)
      } catch {
        throw SimilarMediaFailure(
          path: path,
          stage: .opening,
          error: error,
          diagnosis: "The security-scoped bookmark could not be opened."
        )
      }
      acquiredBookmark = bookmarkData
    } else {
      acquiredBookmark = nil
    }
    defer {
      if let acquiredBookmark {
        accessRegistry.release(acquiredBookmark)
      }
    }
    try cancellation.checkCancelled()

    guard FileManager.default.fileExists(atPath: path) else {
      throw SimilarMediaFailure(
        path: path,
        stage: .opening,
        diagnosis: "Media file does not exist."
      )
    }

    switch mediaType {
    case "image":
      let frame = try describeImage(
        path: path,
        cancellation: cancellation
      )
      return [
        "requestId": requestId,
        "recipe": Self.recipeIdentifier,
        "frames": [frame],
      ]
    case "video":
      let video = try describeVideo(
        path: path,
        requestedTimestampMilliseconds: timestampMilliseconds,
        cancellation: cancellation
      )
      return [
        "requestId": requestId,
        "recipe": Self.recipeIdentifier,
        "durationMs": video.durationMilliseconds,
        "frames": video.frames,
      ]
    default:
      throw SimilarMediaFailure(
        path: path,
        stage: .opening,
        diagnosis: "Unsupported media type."
      )
    }
  }

  private func describeImage(
    path: String,
    cancellation: VisionCancellationToken
  ) throws -> [String: Any] {
    try cancellation.checkCancelled()
    guard let image = ThumbnailHandler.imageAtPath(path) else {
      throw SimilarMediaFailure(
        path: path,
        stage: .decoding,
        error: NSError(
          domain: "SimilarMediaHandler",
          code: 1001,
          userInfo: [NSLocalizedDescriptionKey: "Image decoding returned no CGImage"]
        ),
        diagnosis: "The image could not be decoded by ImageIO."
      )
    }
    return try describeFrame(
      image: image,
      timestampMilliseconds: nil,
      path: path,
      cancellation: cancellation
    )
  }

  private func describeVideo(
    path: String,
    requestedTimestampMilliseconds: Int?,
    cancellation: VisionCancellationToken
  ) throws -> (durationMilliseconds: Int, frames: [[String: Any]]) {
    let asset = AVURLAsset(url: URL(fileURLWithPath: path))
    _ = try VideoPreparationAssetLoader.videoTrack(
      in: asset,
      path: path,
      cancellation: cancellation
    )
    try cancellation.checkCancelled()

    let durationSeconds = CMTimeGetSeconds(asset.duration)
    guard durationSeconds.isFinite, durationSeconds > 0 else {
      throw SimilarMediaFailure(
        path: path,
        stage: .opening,
        diagnosis: "AVFoundation did not provide a finite video duration."
      )
    }

    let requestedSeconds: [Double]
    if let requestedTimestampMilliseconds {
      requestedSeconds = [
        Self.clampedRequestedVideoSecond(
          Double(requestedTimestampMilliseconds) / 1000,
          duration: durationSeconds
        )
      ]
    } else {
      let count = Self.maximumVideoFrames
      if count == 1 {
        requestedSeconds = [0]
      } else {
        requestedSeconds = (0..<count).map { index in
          let fraction = Double(index) / Double(count - 1)
          return Self.clampedVideoSecond(
            durationSeconds * fraction,
            duration: durationSeconds
          )
        }
      }
    }

    let generator = AVAssetImageGenerator(asset: asset)
    generator.appliesPreferredTrackTransform = true
    generator.maximumSize = CGSize(width: 2048, height: 2048)
    let requestedTimeTolerance = requestedTimestampMilliseconds == nil
      ? CMTime(seconds: 0.5, preferredTimescale: 600)
      : CMTime.zero
    generator.requestedTimeToleranceBefore = requestedTimeTolerance
    generator.requestedTimeToleranceAfter = requestedTimeTolerance
    var frames: [[String: Any]] = []
    for requestedSecond in requestedSeconds {
      try cancellation.checkCancelled()
      let requestedTime = CMTime(seconds: requestedSecond, preferredTimescale: 600)
      do {
        guard let decoded = try exactFrame(
          from: generator,
          at: requestedTime,
          cancellation: cancellation
        ) else {
          throw NSError(
            domain: "SimilarMediaHandler",
            code: 1002,
            userInfo: [NSLocalizedDescriptionKey: "Video decoder returned no frame"]
          )
        }
        let actualSeconds = CMTimeGetSeconds(decoded.actualTime)
        guard actualSeconds.isFinite else {
          throw NSError(
            domain: "SimilarMediaHandler",
            code: 1003,
            userInfo: [NSLocalizedDescriptionKey: "Decoded frame has an invalid timestamp"]
          )
        }
        let frame = try autoreleasepool {
          try describeFrame(
            image: decoded.image,
            timestampMilliseconds: Int((max(actualSeconds, 0) * 1000).rounded()),
            path: path,
            cancellation: cancellation
          )
        }
        frames.append(frame)
      } catch {
        if cancellation.isCancelled {
          throw error
        } else if let failure = error as? SimilarMediaFailure {
          throw SimilarMediaFailure(
            copying: failure,
            availableFrameCount: frames.count,
            lastTimestampMilliseconds: frames.last?["timestampMs"] as? Int
          )
        } else if error is VideoPreparationFailure {
          throw error
        }
        throw SimilarMediaFailure(
          path: path,
          stage: .decoding,
          error: error,
          diagnosis: VideoContainerHeaderInspector.openingDiagnosis(for: path),
          availableFrameCount: frames.count,
          lastTimestampMilliseconds: frames.last?["timestampMs"] as? Int
        )
      }
    }
    guard !frames.isEmpty else {
      throw SimilarMediaFailure(
        path: path,
        stage: .decoding,
        diagnosis: "AVFoundation returned no decodable video frames."
      )
    }
    return (
      durationMilliseconds: Int((durationSeconds * 1000).rounded()),
      frames: frames
    )
  }

  private func describeFrame(
    image: CGImage,
    timestampMilliseconds: Int?,
    path: String,
    cancellation: VisionCancellationToken
  ) throws -> [String: Any] {
    try cancellation.checkCancelled()
    let observation: VNFeaturePrintObservation
    do {
      guard let featurePrint = try ThumbnailHandler.featurePrint(
        for: image,
        cancellation: cancellation
      ) else {
        throw NSError(
          domain: "SimilarMediaHandler",
          code: 1004,
          userInfo: [NSLocalizedDescriptionKey: "Vision returned no feature print"]
        )
      }
      observation = featurePrint
    } catch {
      throw SimilarMediaFailure(
        path: path,
        stage: .descriptorGeneration,
        error: error,
        diagnosis: "Vision could not generate a feature-print descriptor."
      )
    }

    let archivedDescriptor: Data
    do {
      archivedDescriptor = try Self.archive(featurePrint: observation)
    } catch {
      throw SimilarMediaFailure(
        path: path,
        stage: .descriptorGeneration,
        error: error,
        diagnosis: "Vision's feature-print observation could not be archived."
      )
    }

    let subjects: [String: Double]
    do {
      subjects = try Self.classifications(for: image, cancellation: cancellation)
    } catch {
      throw SimilarMediaFailure(
        path: path,
        stage: .classification,
        error: error,
        diagnosis: "Vision could not classify the decoded frame."
      )
    }
    try cancellation.checkCancelled()

    var frame: [String: Any] = [
      "timestampMs": NSNull(),
      "visualDescriptor": FlutterStandardTypedData(bytes: archivedDescriptor),
      "subjects": subjects,
    ]
    if timestampMilliseconds == nil {
      frame["timestampMs"] = NSNull()
    } else if let timestampMilliseconds {
      frame["timestampMs"] = timestampMilliseconds
    }
    return frame
  }

  private func compareVisualDescriptors(
    _ call: FlutterMethodCall,
    result: @escaping FlutterResult
  ) {
    guard let arguments = call.arguments as? [String: Any],
          let rawSources = arguments["sourceDescriptors"] as? [Any],
          let rawCandidates = arguments["candidateDescriptors"] as? [Any],
          !rawSources.isEmpty,
          !rawCandidates.isEmpty,
          rawSources.count <= 256,
          rawCandidates.count <= 256 else {
      result(Self.invalidArgumentsError(
        message: "Non-empty descriptor arrays of at most 256 items are required"
      ))
      return
    }
    let requestId = arguments["requestId"] as? String
    let task: VisionCancellationToken?
    if let requestId, !requestId.isEmpty {
      guard let startedTask = beginTask(requestId: requestId) else {
        result(Self.cancelledError())
        return
      }
      task = startedTask
    } else {
      task = nil
    }
    workQueue.async {
      defer {
        if let requestId, let task {
          self.endTask(requestId: requestId, task: task)
        }
      }
      do {
        try task?.checkCancelled()
        let sourceData = try rawSources.map(Self.descriptorData)
        let candidateData = try rawCandidates.map(Self.descriptorData)
        let match = try Self.bestDescriptorMatch(
          sources: sourceData,
          candidates: candidateData,
          cancellation: task
        )
        try task?.checkCancelled()
        DispatchQueue.main.async { result(match) }
      } catch {
        if task?.isCancelled == true {
          DispatchQueue.main.async { result(Self.cancelledError()) }
        } else {
          DispatchQueue.main.async { result(Self.flutterError(for: error)) }
        }
      }
    }
  }

  private func cancelSimilarMedia(
    _ call: FlutterMethodCall,
    result: @escaping FlutterResult
  ) {
    guard let arguments = call.arguments as? [String: Any],
          let requestId = arguments["requestId"] as? String,
          !requestId.isEmpty else {
      result(Self.invalidArgumentsError(message: "requestId is required"))
      return
    }
    taskLock.lock()
    if let task = tasks[requestId] {
      task.cancel()
    } else {
      if cancelledBeforeStart.count >= Self.maximumCancellationTombstones,
         let oldest = cancelledBeforeStart.first {
        cancelledBeforeStart.remove(oldest)
      }
      cancelledBeforeStart.insert(requestId)
    }
    taskLock.unlock()
    result(nil)
  }

  private func beginTask(requestId: String) -> VisionCancellationToken? {
    taskLock.lock()
    defer { taskLock.unlock() }
    if cancelledBeforeStart.remove(requestId) != nil {
      return nil
    }
    tasks[requestId]?.cancel()
    let task = VisionCancellationToken()
    tasks[requestId] = task
    return task
  }

  private func endTask(requestId: String, task: VisionCancellationToken) {
    taskLock.lock()
    if tasks[requestId] === task {
      tasks.removeValue(forKey: requestId)
    }
    taskLock.unlock()
  }

  private func exactFrame(
    from generator: AVAssetImageGenerator,
    at time: CMTime,
    cancellation: VisionCancellationToken
  ) throws -> (image: CGImage, actualTime: CMTime)? {
    let semaphore = DispatchSemaphore(value: 0)
    let lock = NSLock()
    var image: CGImage?
    var actualTime = CMTime.zero
    var generationError: Error?
    var didFinish = false
    let removeCancellation = cancellation.register {
      generator.cancelAllCGImageGeneration()
      semaphore.signal()
    }
    defer { removeCancellation() }
    generator.generateCGImagesAsynchronously(forTimes: [NSValue(time: time)]) {
      _, generatedImage, generatedActualTime, generationResult, error in
      lock.lock()
      guard !didFinish else {
        lock.unlock()
        return
      }
      didFinish = true
      image = generatedImage
      actualTime = generatedActualTime
      if generationResult == .cancelled {
        generationError = NSError(
          domain: "SimilarMediaHandler",
          code: 1005,
          userInfo: [NSLocalizedDescriptionKey: "Video frame generation was cancelled"]
        )
      } else if let error {
        generationError = error
      }
      lock.unlock()
      semaphore.signal()
    }
    while semaphore.wait(timeout: .now() + 0.05) == .timedOut {
      try cancellation.checkCancelled()
    }
    try cancellation.checkCancelled()
    if let generationError {
      throw generationError
    }
    guard let image else { return nil }
    return (image: image, actualTime: actualTime)
  }

  static func archive(featurePrint: VNFeaturePrintObservation) throws -> Data {
    try NSKeyedArchiver.archivedData(
      withRootObject: featurePrint,
      requiringSecureCoding: true
    )
  }

  static func unarchive(featurePrint data: Data) throws -> VNFeaturePrintObservation {
    guard let observation = try NSKeyedUnarchiver.unarchivedObject(
      ofClass: VNFeaturePrintObservation.self,
      from: data
    ) else {
      throw SimilarMediaFailure(
        path: "",
        stage: .comparison,
        diagnosis: "The archived Vision descriptor was empty or corrupt."
      )
    }
    return observation
  }

  static func bestDescriptorMatch(
    sources: [Data],
    candidates: [Data],
    cancellation: VisionCancellationToken? = nil
  ) throws -> [String: Any] {
    let sourcePrints = try sources.map(unarchive(featurePrint:))
    let candidatePrints = try candidates.map(unarchive(featurePrint:))
    var bestDistance = Float.greatestFiniteMagnitude
    var bestSourceIndex: Int?
    var bestCandidateIndex: Int?
    for (sourceIndex, source) in sourcePrints.enumerated() {
      try cancellation?.checkCancelled()
      for (candidateIndex, candidate) in candidatePrints.enumerated() {
        try cancellation?.checkCancelled()
        var distance: Float = 0
        do {
          try source.computeDistance(&distance, to: candidate)
        } catch {
          throw SimilarMediaFailure(
            path: "",
            stage: .comparison,
            error: error,
            diagnosis: "The archived Vision descriptors use incompatible revisions or dimensions."
          )
        }
        if distance < bestDistance {
          bestDistance = distance
          bestSourceIndex = sourceIndex
          bestCandidateIndex = candidateIndex
        }
      }
    }
    guard let bestSourceIndex, let bestCandidateIndex,
          bestDistance.isFinite else {
      throw SimilarMediaFailure(
        path: "",
        stage: .comparison,
        diagnosis: "No compatible Vision descriptor pair was available."
      )
    }
    return [
      "bestDistance": Double(bestDistance),
      "sourceIndex": bestSourceIndex,
      "candidateIndex": bestCandidateIndex,
    ]
  }

  static func classifications(
    for image: CGImage,
    cancellation: VisionCancellationToken? = nil
  ) throws -> [String: Double] {
    try cancellation?.checkCancelled()
    let request = VNClassifyImageRequest()
    request.revision = VNClassifyImageRequestRevision1
    request.usesCPUOnly = false
    let removeCancellation = cancellation?.register { request.cancel() }
    defer { removeCancellation?() }
    let handler = VNImageRequestHandler(cgImage: image, options: [:])
    try handler.perform([request])
    try cancellation?.checkCancelled()
    let observations = (request.results ?? [])
      .filter { $0.confidence >= minimumClassificationConfidence }
      .sorted { first, second in
        if first.confidence == second.confidence {
          return first.identifier < second.identifier
        }
        return first.confidence > second.confidence
      }
    var labels: [String: Double] = [:]
    for observation in observations.prefix(maximumClassificationResults) {
      labels[observation.identifier] = Double(observation.confidence)
    }
    return labels
  }

  private static func descriptorData(_ value: Any) throws -> Data {
    if let typedData = value as? FlutterStandardTypedData {
      return typedData.data
    }
    if let data = value as? Data {
      return data
    }
    throw SimilarMediaFailure(
      path: "",
      stage: .comparison,
      diagnosis: "A descriptor was not FlutterStandardTypedData."
    )
  }

  private static func clampedVideoSecond(_ second: Double, duration: Double) -> Double {
    let lastDecodableSecond = max(duration - 0.05, 0)
    return min(max(second, 0), lastDecodableSecond)
  }

  private static func clampedRequestedVideoSecond(
    _ second: Double,
    duration: Double
  ) -> Double {
    guard second.isFinite else { return 0 }
    guard second >= 0 else { return 0 }
    guard second < duration else {
      return max(duration - min(explicitVideoEndEpsilon, duration), 0)
    }
    return second
  }

  private static func optionalInteger(_ value: Any?) -> Int? {
    if let value = value as? Int {
      return value
    }
    if let value = value as? NSNumber {
      return value.intValue
    }
    return nil
  }

  private func finish(_ result: @escaping FlutterResult, payload: [String: Any]) {
    DispatchQueue.main.async { result(payload) }
  }

  private func finish(_ result: @escaping FlutterResult, error: FlutterError) {
    DispatchQueue.main.async { result(error) }
  }

  private static func invalidArgumentsError(message: String) -> FlutterError {
    FlutterError(code: "INVALID_ARGUMENTS", message: message, details: nil)
  }

  private static func cancelledError() -> FlutterError {
    FlutterError(
      code: "CANCELLED",
      message: "Similar media description was cancelled",
      details: ["stage": SimilarMediaStage.cancellation.rawValue]
    )
  }

  private static func flutterError(for error: Error) -> FlutterError {
    if let failure = error as? SimilarMediaFailure {
      return FlutterError(
        code: "SIMILAR_MEDIA_FAILED",
        message: failure.localizedDescription,
        details: failure.diagnosticDetails
      )
    }
    if let failure = error as? VideoPreparationFailure {
      var details = failure.diagnosticDetails
      details["operation"] = "similarMedia"
      details["processedFrameCount"] = failure.availableFrameCount
      if let lastTimestampMilliseconds = failure.lastTimestampMilliseconds {
        details["lastTimestampMs"] = lastTimestampMilliseconds
      }
      return FlutterError(
        code: "SIMILAR_MEDIA_FAILED",
        message: failure.localizedDescription,
        details: details
      )
    }
    let native = error as NSError
    return FlutterError(
      code: "SIMILAR_MEDIA_FAILED",
      message: error.localizedDescription,
      details: [
        "stage": SimilarMediaStage.comparison.rawValue,
        "nativeErrorDomain": native.domain,
        "nativeErrorCode": native.code,
        "nativeErrorDescription": native.localizedDescription,
      ]
    )
  }
}

private enum SimilarMediaStage: String {
  case opening
  case decoding
  case descriptorGeneration
  case classification
  case comparison
  case cancellation
}

private struct SimilarMediaFailure: LocalizedError {
  let path: String
  let stage: SimilarMediaStage
  let nativeErrorDomain: String?
  let nativeErrorCode: Int?
  let nativeErrorDescription: String?
  let underlyingError: String?
  let underlyingErrorDomain: String?
  let underlyingErrorCode: Int?
  let diagnosis: String?
  let availableFrameCount: Int
  let lastTimestampMilliseconds: Int?

  init(
    path: String,
    stage: SimilarMediaStage,
    error: Error? = nil,
    diagnosis: String? = nil,
    availableFrameCount: Int = 0,
    lastTimestampMilliseconds: Int? = nil
  ) {
    self.path = path
    self.stage = stage
    let native = error.map { $0 as NSError }
    let underlying = native?.userInfo[NSUnderlyingErrorKey] as? NSError
    nativeErrorDomain = native.map { Self.bound($0.domain) }
    nativeErrorCode = native?.code
    nativeErrorDescription = native.map { Self.bound($0.localizedDescription) }
    underlyingError = underlying.map { Self.bound($0.localizedDescription) }
    underlyingErrorDomain = underlying.map { Self.bound($0.domain) }
    underlyingErrorCode = underlying?.code
    self.diagnosis = diagnosis.map(Self.bound)
    self.availableFrameCount = max(availableFrameCount, 0)
    self.lastTimestampMilliseconds = lastTimestampMilliseconds
  }

  init(
    copying failure: SimilarMediaFailure,
    availableFrameCount: Int,
    lastTimestampMilliseconds: Int?
  ) {
    path = failure.path
    stage = failure.stage
    nativeErrorDomain = failure.nativeErrorDomain
    nativeErrorCode = failure.nativeErrorCode
    nativeErrorDescription = failure.nativeErrorDescription
    underlyingError = failure.underlyingError
    underlyingErrorDomain = failure.underlyingErrorDomain
    underlyingErrorCode = failure.underlyingErrorCode
    diagnosis = failure.diagnosis
    self.availableFrameCount = max(availableFrameCount, 0)
    self.lastTimestampMilliseconds = lastTimestampMilliseconds
  }

  var errorDescription: String? {
    var message = "Could not prepare media while \(stage.rawValue)"
    if !path.isEmpty {
      message += " at \(path)"
    }
    if let diagnosis, !diagnosis.isEmpty {
      message += ". \(diagnosis)"
    } else if let nativeErrorDescription, !nativeErrorDescription.isEmpty {
      message += ": \(nativeErrorDescription)"
    }
    return message
  }

    var diagnosticDetails: [String: Any] {
      var details: [String: Any] = [
        "stage": stage.rawValue,
        "availableFrameCount": availableFrameCount,
        "processedFrameCount": availableFrameCount,
      ]
    if !path.isEmpty {
      details["path"] = path
    }
    if let lastTimestampMilliseconds {
      details["lastTimestampMilliseconds"] = lastTimestampMilliseconds
      details["lastTimestampMs"] = lastTimestampMilliseconds
    }
    if let nativeErrorDomain {
      details["nativeErrorDomain"] = nativeErrorDomain
      details["domain"] = nativeErrorDomain
    }
    if let nativeErrorCode {
      details["nativeErrorCode"] = nativeErrorCode
      details["code"] = nativeErrorCode
    }
    if let nativeErrorDescription {
      details["nativeErrorDescription"] = nativeErrorDescription
    }
    if let underlyingError {
      details["underlyingError"] = underlyingError
      details["underlyingMessage"] = underlyingError
    }
    if let underlyingErrorDomain {
      details["underlyingErrorDomain"] = underlyingErrorDomain
      details["underlyingDomain"] = underlyingErrorDomain
    }
    if let underlyingErrorCode {
      details["underlyingErrorCode"] = underlyingErrorCode
      details["underlyingCode"] = underlyingErrorCode
    }
    if let diagnosis {
      details["diagnosis"] = diagnosis
    }
    return details
  }

  private static func bound(_ value: String) -> String {
    String(value.prefix(512))
  }
}
