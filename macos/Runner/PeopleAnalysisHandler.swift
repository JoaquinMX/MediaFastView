import FlutterMacOS
import Foundation

private struct PeopleAnalysisHandlerFailure: Error {
  let code: String
  let message: String

  var flutterError: FlutterError {
    FlutterError(code: code, message: message, details: nil)
  }
}

/// Serializes offline People inference and HNSW storage work for Flutter.
final class PeopleAnalysisHandler: NSObject {
  init(
    accessRegistry: SecurityScopedAccessRegistry,
    modelDirectory: URL? = Bundle.main.resourceURL?.appendingPathComponent(
      "models",
      isDirectory: true
    )
  ) {
    self.accessRegistry = accessRegistry
    if let modelDirectory {
      engine = PeopleAnalysisEngine(modelDirectory: modelDirectory.path)
    } else {
      engine = nil
    }
    super.init()
  }

  private let accessRegistry: SecurityScopedAccessRegistry
  private let engine: PeopleAnalysisEngine?
  private let workQueue = DispatchQueue(
    label: "com.joaquinmx.media_fast_view.people-analysis",
    qos: .utility
  )
  private let taskLock = NSLock()
  private var tasks: [String: VisionCancellationToken] = [:]
  private var cancelledBeforeStart: Set<String> = []
  private static let maximumCancellationTombstones = 256

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "capabilities":
      result(engine?.capabilities() ?? [
        "supported": false,
        "modelVersion": "opencv-4.13.0-yunet-2023mar-sface-2021dec-v1",
        "recipe": "opencv-4.13.0+yunet-2023mar+sface-2021dec+oriented-imageio-2048-v1",
        "unsupportedReason": "Bundled People model resources are unavailable.",
      ])
    case "analyze":
      analyze(call, result: result)
    case "cancel":
      cancel(call, result: result)
    case "replaceIndexShard":
      performIndexOperation(call, result: result) { [weak self] arguments in
        guard let self, let engine = self.engine else {
          throw Self.unsupportedError()
        }
        var payload = arguments
        payload["directory"] = try self.validateIndexDirectory(arguments["directory"])
        return try engine.replaceIndexShard(withArguments: payload)
      }
    case "searchIndex":
      performIndexOperation(call, result: result) { [weak self] arguments in
        guard let self, let engine = self.engine else {
          throw Self.unsupportedError()
        }
        var payload = arguments
        payload["directory"] = try self.validateIndexDirectory(arguments["directory"])
        return try engine.searchIndex(withArguments: payload)
      }
    case "removeIndexShard":
      performIndexOperation(call, result: result) { [weak self] arguments in
        guard let self, let engine = self.engine else {
          throw Self.unsupportedError()
        }
        var payload = arguments
        payload["directory"] = try self.validateIndexDirectory(arguments["directory"])
        try engine.removeIndexShard(withArguments: payload)
        return nil
      }
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func analyze(
    _ call: FlutterMethodCall,
    result: @escaping FlutterResult
  ) {
    guard let arguments = call.arguments as? [String: Any],
          let requestId = arguments["requestId"] as? String,
          !requestId.isEmpty,
          let path = arguments["path"] as? String,
          !path.isEmpty else {
      result(Self.invalidArgumentsError(
        "requestId and path are required for People analysis."
      ))
      return
    }
    guard let task = beginTask(requestId: requestId) else {
      result(Self.cancelledError())
      return
    }
    workQueue.async { [weak self] in
      autoreleasepool {
        guard let self else { return }
        defer { self.endTask(requestId: requestId, task: task) }
        do {
          try task.checkCancelled()
          guard let engine = self.engine else {
            throw Self.unsupportedError()
          }
          let bookmarkData = arguments["bookmarkData"] as? String
          var acquiredBookmark: String?
          defer {
            if let acquiredBookmark {
              self.accessRegistry.release(acquiredBookmark)
            }
          }
          if let bookmarkData, !bookmarkData.isEmpty {
            let accessPath: String
            do {
              accessPath = try self.accessRegistry.acquire(bookmarkData)
            } catch {
              throw PeopleAnalysisHandlerFailure(
                code: "bookmark_access_failed",
                message: error.localizedDescription
              )
            }
            acquiredBookmark = bookmarkData
            try Self.validateSelectedPath(path, underBookmarkRoot: accessPath)
          }
          let payload = try engine.analyzeImage(
            withArguments: arguments,
            cancellationCheck: { task.isCancelled }
          )
          try task.checkCancelled()
          self.finish(result, payload: payload)
        } catch {
          self.finish(result, error: Self.flutterError(for: error, task: task))
        }
      }
    }
  }

  private func cancel(
    _ call: FlutterMethodCall,
    result: @escaping FlutterResult
  ) {
    guard let arguments = call.arguments as? [String: Any],
          let requestId = arguments["requestId"] as? String,
          !requestId.isEmpty else {
      result(Self.invalidArgumentsError("requestId is required for cancellation."))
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

  private func performIndexOperation(
    _ call: FlutterMethodCall,
    result: @escaping FlutterResult,
    operation: @escaping ([String: Any]) throws -> Any?
  ) {
    guard let arguments = call.arguments as? [String: Any] else {
      result(Self.invalidArgumentsError("Index operation arguments are required."))
      return
    }
    workQueue.async {
      autoreleasepool {
        do {
          let payload = try operation(arguments)
          DispatchQueue.main.async { result(payload) }
        } catch {
          DispatchQueue.main.async { result(Self.flutterError(for: error)) }
        }
      }
    }
  }

  private func validateIndexDirectory(_ value: Any?) throws -> String {
    guard let path = value as? String, !path.isEmpty else {
      throw PeopleAnalysisHandlerFailure(
        code: "invalid_arguments",
        message: "A People index directory is required."
      )
    }
    let supportURL = try FileManager.default.url(
      for: .applicationSupportDirectory,
      in: .userDomainMask,
      appropriateFor: nil,
      create: true
    ).resolvingSymlinksInPath().standardizedFileURL
    let directoryURL = URL(fileURLWithPath: path, isDirectory: true)
      .resolvingSymlinksInPath()
      .standardizedFileURL
    let supportPath = supportURL.path.hasSuffix("/")
      ? supportURL.path
      : supportURL.path + "/"
    guard directoryURL.path == supportURL.path ||
      directoryURL.path.hasPrefix(supportPath) else {
      throw PeopleAnalysisHandlerFailure(
        code: "invalid_arguments",
        message: "People index data must stay under Application Support."
      )
    }
    return directoryURL.path
  }

  /// Confirms the selected photo is the bookmarked file or is below a
  /// bookmarked directory without replacing it with the directory URL.
  private static func validateSelectedPath(
    _ selectedPath: String,
    underBookmarkRoot bookmarkRoot: String
  ) throws {
    let fileManager = FileManager.default
    let root = URL(fileURLWithPath: bookmarkRoot)
      .resolvingSymlinksInPath()
      .standardizedFileURL
    let selected = URL(fileURLWithPath: selectedPath)
      .resolvingSymlinksInPath()
      .standardizedFileURL
    var rootIsDirectory = ObjCBool(false)
    guard fileManager.fileExists(atPath: root.path, isDirectory: &rootIsDirectory) else {
      throw PeopleAnalysisHandlerFailure(
        code: "bookmark_access_failed",
        message: "The bookmarked location is no longer available."
      )
    }
    let belongsToBookmark: Bool
    if rootIsDirectory.boolValue {
      let rootPrefix = root.path.hasSuffix("/") ? root.path : root.path + "/"
      belongsToBookmark = selected.path == root.path ||
        selected.path.hasPrefix(rootPrefix)
    } else {
      belongsToBookmark = selected.path == root.path
    }
    guard belongsToBookmark else {
      throw PeopleAnalysisHandlerFailure(
        code: "bookmark_path_mismatch",
        message: "The selected photo is not covered by its security bookmark."
      )
    }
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

  private static func unsupportedError() -> PeopleAnalysisHandlerFailure {
    PeopleAnalysisHandlerFailure(
      code: "unsupported",
      message: "Offline People analysis is not bundled on this platform."
    )
  }

  private func finish(
    _ result: @escaping FlutterResult,
    payload: Any
  ) {
    DispatchQueue.main.async { result(payload) }
  }

  private func finish(
    _ result: @escaping FlutterResult,
    error: FlutterError
  ) {
    DispatchQueue.main.async { result(error) }
  }

  private static func flutterError(
    for error: Error,
    task: VisionCancellationToken? = nil
  ) -> FlutterError {
    if task?.isCancelled == true {
      return cancelledError()
    }
    if let failure = error as? PeopleAnalysisHandlerFailure {
      return failure.flutterError
    }
    let nsError = error as NSError
    let code = nsError.userInfo["peopleCode"] as? String ??
      (error as? FlutterError)?.code ?? "people_analysis_failed"
    return FlutterError(
      code: code,
      message: nsError.localizedDescription,
      details: nsError.userInfo
    )
  }

  private static func invalidArgumentsError(_ message: String) -> FlutterError {
    FlutterError(code: "invalid_arguments", message: message, details: nil)
  }

  private static func cancelledError() -> FlutterError {
    FlutterError(
      code: "cancelled",
      message: "People analysis was cancelled.",
      details: ["stage": "cancellation"]
    )
  }
}
