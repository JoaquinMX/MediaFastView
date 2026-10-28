import FlutterMacOS
import Foundation

/// Holds one or more security-scoped resource accesses for the duration of a
/// sandboxed file operation.
///
/// A transfer between two directories needs *two* scopes held at once — the
/// source root's bookmark and the destination root's — which is why this is a
/// collection rather than the single `URL` that `moveToTrash` used to keep.
private final class ScopedAccess {
    private var accessed: [URL] = []

    /// Resolves `bookmarkBase64` and starts security-scoped access to it.
    ///
    /// Deliberately tolerant: a resolution or start failure is logged and the
    /// caller proceeds anyway, because the operation can still succeed for a
    /// path the process can already reach.
    func begin(_ bookmarkBase64: String?, label: String, log: (String) -> Void) {
        guard let bookmarkBase64,
              let data = Data(base64Encoded: bookmarkBase64) else { return }

        do {
            var isStale = false
            let url = try URL(resolvingBookmarkData: data,
                              options: .withSecurityScope,
                              relativeTo: nil,
                              bookmarkDataIsStale: &isStale)
            if isStale {
                log("The \(label) bookmark is stale")
            }
            // A transfer within one library root resolves the same URL twice;
            // starting it twice would need two stops to balance.
            guard !accessed.contains(where: { $0.path == url.path }) else { return }

            if url.startAccessingSecurityScopedResource() {
                accessed.append(url)
            } else {
                log("Failed to start accessing the \(label) bookmark; attempting anyway")
            }
        } catch {
            log("Failed to resolve the \(label) bookmark: \(error); attempting anyway")
        }
    }

    func endAll() {
        for url in accessed.reversed() {
            url.stopAccessingSecurityScopedResource()
        }
        accessed.removeAll()
    }
}

private enum TransferKind {
    case move
    case copy

    var verb: String {
        switch self {
        case .move: return "Move"
        case .copy: return "Copy"
        }
    }

    var failureCode: String {
        switch self {
        case .move: return "MOVE_FAILED"
        case .copy: return "COPY_FAILED"
        }
    }
}

private enum TransferOutcome {
    case success([String: Any])
    case failure(FlutterError)
}

struct BookmarkResolution {
    let resolvedPath: String
    let isStale: Bool
}

class BookmarkHandler: NSObject {
    init(
        accessRegistry: SecurityScopedAccessRegistry = SecurityScopedAccessRegistry(),
        bookmarkResolver: @escaping (Data) throws -> BookmarkResolution = BookmarkHandler.resolveBookmarkData
    ) {
        self.accessRegistry = accessRegistry
        self.bookmarkResolver = bookmarkResolver
        super.init()
    }

    private let accessRegistry: SecurityScopedAccessRegistry
    private let bookmarkResolver: (Data) throws -> BookmarkResolution
    // Keep start/stop ordered while slow bookmark resolution stays off Flutter's platform thread.
    private let bookmarkWorkQueue = DispatchQueue(
        label: "com.joaquinmx.media_fast_view.bookmarks",
        qos: .utility
    )
    // Long filesystem operations must not delay bookmark validation or access changes.
    private let fileOperationQueue = DispatchQueue(
        label: "com.joaquinmx.media_fast_view.bookmark-file-operations",
        qos: .utility
    )

    func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
        switch call.method {
        case "createBookmark":
            handleCreateBookmark(call, result: result)
        case "selectDirectoryAndCreateBookmark":
            handleSelectDirectoryAndCreateBookmark(call, result: result)
        case "resolveBookmark":
            handleResolveBookmark(call, result: result)
        case "inspectBookmark":
            handleInspectBookmark(call, result: result)
        case "isBookmarkValid":
            handleIsBookmarkValid(call, result: result)
        case "startAccessingBookmark":
            handleStartAccessingBookmark(call, result: result)
        case "stopAccessingBookmark":
            handleStopAccessingBookmark(call, result: result)
        case "moveToTrash":
            handleMoveToTrash(call, result: result)
        case "moveItem":
            handleTransfer(call, kind: .move, result: result)
        case "copyItem":
            handleTransfer(call, kind: .copy, result: result)
        case "verifyFileSystemIdentity":
            handleVerifyFileSystemIdentity(call, result: result)
        case "revealInFinder":
            handleRevealInFinder(call, result: result)
        default:
            result(FlutterMethodNotImplemented)
        }
    }

    // MARK: - Reveal

    /// Opens Finder with the item selected, inside security-scoped access to the
    /// enclosing bookmarked directory.
    ///
    /// `NSWorkspace` rather than shelling out to `open -R`: the app is sandboxed,
    /// so the reveal has to happen within an access session for the user-selected
    /// root that covers this path.
    private func handleRevealInFinder(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
        guard let args = call.arguments as? [String: Any],
              let path = args["path"] as? String else {
            logError("Invalid arguments for revealInFinder")
            result(FlutterError(code: "INVALID_ARGUMENTS",
                               message: "Path is required",
                               details: nil))
            return
        }

        fileOperationQueue.async { [self] in
            let scopes = ScopedAccess()
            scopes.begin(args["bookmarkData"] as? String, label: "enclosing directory") {
                self.logWarning($0)
            }

            guard FileManager.default.fileExists(atPath: path) else {
                scopes.endAll()
                self.logError("Cannot reveal a path that does not exist: \(path)")
                self.replyOnMain(
                    result,
                    value: FlutterError(
                        code: "NOT_FOUND",
                        message: "File does not exist: \(path)",
                        details: nil
                    )
                )
                return
            }

            DispatchQueue.main.async {
                let fileURL = URL(fileURLWithPath: path)
                NSWorkspace.shared.activateFileViewerSelecting([fileURL])
                self.logInfo("Revealed item in Finder: \(path)")
                self.fileOperationQueue.async {
                    scopes.endAll()
                    self.replyOnMain(result, value: nil)
                }
            }
        }
    }

    // MARK: - Transfer (move / copy)

    /// Checks same-volume move continuity without assuming that a matching
    /// directory name or size identifies the original item.
    private func handleVerifyFileSystemIdentity(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
        guard let args = call.arguments as? [String: Any],
              let path = args["path"] as? String,
              let device = args["device"] as? NSNumber,
              let inode = args["inode"] as? NSNumber else {
            result(FlutterError(code: "INVALID_ARGUMENTS",
                                message: "A path and filesystem identity are required",
                                details: nil))
            return
        }
        fileOperationQueue.async { [self] in
            let response = self.verifyFileSystemIdentity(
                path: path,
                device: device,
                inode: inode,
                bookmarkData: args["bookmarkData"] as? String
            )
            self.replyOnMain(result, value: response)
        }
    }

    private func verifyFileSystemIdentity(
        path: String,
        device: NSNumber,
        inode: NSNumber,
        bookmarkData: String?
    ) -> Any {
        let scopes = ScopedAccess()
        defer { scopes.endAll() }
        scopes.begin(bookmarkData, label: "destination") { self.logWarning($0) }
        do {
            let attributes = try FileManager.default.attributesOfItem(atPath: path)
            return (attributes[.systemNumber] as? NSNumber) == device &&
                (attributes[.systemFileNumber] as? NSNumber) == inode
        } catch {
            return FlutterError(
                code: "FILE_IDENTITY_UNAVAILABLE",
                message: "Could not verify the moved item's filesystem identity",
                details: nil
            )
        }
    }

    /// Moves or copies an item between directories inside security-scoped access
    /// to both the source and the destination.
    private func handleTransfer(_ call: FlutterMethodCall, kind: TransferKind, result: @escaping FlutterResult) {
        guard let args = call.arguments as? [String: Any],
              let sourcePath = args["sourcePath"] as? String,
              let destinationPath = args["destinationPath"] as? String else {
            logError("Invalid arguments for \(kind.verb.lowercased())Item")
            result(FlutterError(code: "INVALID_ARGUMENTS",
                               message: "sourcePath and destinationPath are required",
                               details: nil))
            return
        }

        let sourceBookmark = args["sourceBookmarkData"] as? String
        let destinationBookmark = args["destinationBookmarkData"] as? String
        let keepBoth = (args["conflictStrategy"] as? String) == "keepBoth"
        let receiptPath = args["journalReceiptPath"] as? String

        // A cross-volume transfer copies every byte, which for a large video can
        // take many seconds. Running that on the platform thread would freeze the
        // whole UI, so unlike moveToTrash this is dispatched off it.
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self else { return }

            let scopes = ScopedAccess()
            defer { scopes.endAll() }
            scopes.begin(sourceBookmark, label: "source") { self.logWarning($0) }
            scopes.begin(destinationBookmark, label: "destination") { self.logWarning($0) }

            let outcome = self.performTransfer(kind: kind,
                                               sourcePath: sourcePath,
                                               destinationPath: destinationPath,
                                               keepBoth: keepBoth,
                                               receiptPath: receiptPath)

            DispatchQueue.main.async {
                switch outcome {
                case .success(let payload):
                    result(payload)
                case .failure(let error):
                    result(error)
                }
            }
        }
    }

    private func performTransfer(kind: TransferKind,
                                 sourcePath: String,
                                 destinationPath: String,
                                 keepBoth: Bool,
                                 receiptPath: String? = nil) -> TransferOutcome {
        let fileManager = FileManager.default

        // Resolve symlinks on both sides so the containment checks below compare
        // real locations — a descendant reached through a link would otherwise
        // slip past them.
        let source = URL(fileURLWithPath: sourcePath).standardizedFileURL.resolvingSymlinksInPath()
        let requestedDestination = URL(fileURLWithPath: destinationPath).standardizedFileURL
        let destinationParent = requestedDestination.deletingLastPathComponent().resolvingSymlinksInPath()
        var destination = destinationParent.appendingPathComponent(requestedDestination.lastPathComponent)

        var sourceIsDirectory: ObjCBool = false
        guard fileManager.fileExists(atPath: source.path, isDirectory: &sourceIsDirectory) else {
            return .failure(FlutterError(code: "SOURCE_NOT_FOUND",
                                        message: "The item no longer exists: \(source.path)",
                                        details: nil))
        }

        var parentIsDirectory: ObjCBool = false
        guard fileManager.fileExists(atPath: destinationParent.path, isDirectory: &parentIsDirectory),
              parentIsDirectory.boolValue else {
            return .failure(FlutterError(code: "DESTINATION_PARENT_NOT_FOUND",
                                        message: "The destination folder does not exist: \(destinationParent.path)",
                                        details: nil))
        }

        guard destination.path != source.path else {
            return .failure(FlutterError(code: "SAME_PATH",
                                        message: "The item is already in that folder",
                                        details: nil))
        }

        if sourceIsDirectory.boolValue,
           destination.path.hasPrefix(source.path + "/") {
            return .failure(FlutterError(code: "DESTINATION_INSIDE_SOURCE",
                                        message: "A folder cannot be moved into itself or one of its subfolders",
                                        details: nil))
        }

        // Collision handling lives here rather than in Dart: only this call holds
        // the security scope needed to probe the destination, and any Dart-side
        // probe would race the transfer itself. `fileExists` also honours the
        // volume's case-folding, so photo.JPG vs photo.jpg collides correctly on
        // APFS/HFS+ for free.
        var renamed = false
        if fileManager.fileExists(atPath: destination.path) {
            let suggestion = uniqueDestination(for: destination)

            guard keepBoth else {
                return .failure(FlutterError(
                    code: "DESTINATION_EXISTS",
                    message: "An item named \"\(destination.lastPathComponent)\" already exists in that folder",
                    details: [
                        "destinationPath": destination.path,
                        "suggestedPath": (suggestion ?? destination).path,
                    ]))
            }

            guard let suggestion else {
                return .failure(FlutterError(
                    code: "NAME_COLLISION_UNRESOLVED",
                    message: "Could not find an unused name for \"\(destination.lastPathComponent)\"",
                    details: nil))
            }

            destination = suggestion
            renamed = true
        }

        let sameVolume = isSameVolume(source, destinationParent)
        var journalSourceSize: Int?
        var journalSourceModifiedEpochMs: Int?
        var journalSourceDevice: NSNumber?
        var journalSourceInode: NSNumber?

        // Collections must recover the actual destination after a keep-both
        // rename, even when the app exits before Dart receives the result.
        // Fail before touching the source if its durable intent cannot be saved.
        if let receiptPath {
            do {
                let attributes = try fileManager.attributesOfItem(atPath: source.path)
                let modified = attributes[.modificationDate] as? Date ?? Date()
                journalSourceSize = (attributes[.size] as? NSNumber)?.intValue ?? 0
                journalSourceModifiedEpochMs = Int(modified.timeIntervalSince1970 * 1000)
                journalSourceDevice = attributes[.systemNumber] as? NSNumber
                journalSourceInode = attributes[.systemFileNumber] as? NSNumber
                var prepared: [String: Any] = [
                    "phase": "prepared",
                    "requestedSourcePath": sourcePath,
                    "sourcePath": source.path,
                    "destinationPath": destination.path,
                    "renamed": renamed,
                    "sameVolume": sameVolume,
                    "size": (attributes[.size] as? NSNumber)?.intValue ?? 0,
                    "modifiedEpochMs": Int(modified.timeIntervalSince1970 * 1000),
                    "isDirectory": sourceIsDirectory.boolValue,
                    "sourceSize": journalSourceSize!,
                    "sourceModifiedEpochMs": journalSourceModifiedEpochMs!,
                ]
                prepared["sourceDevice"] = journalSourceDevice
                prepared["sourceInode"] = journalSourceInode
                try writeTransferReceipt(prepared, path: receiptPath)
            } catch {
                return .failure(FlutterError(code: "TRANSFER_JOURNAL_FAILED",
                                            message: "Could not save move recovery information: \(error)",
                                            details: nil))
            }
        }

        do {
            switch kind {
            case .move:
                try fileManager.moveItem(at: source, to: destination)
            case .copy:
                try fileManager.copyItem(at: source, to: destination)
                // copyItem preserves the modification date. Media ids are
                // sha256(size_mtime_name), so without a fresh stamp the copy
                // would hash to its source's id and overwrite the source's row
                // in the cache.
                stampCopiedItem(destination, recursively: sourceIsDirectory.boolValue)
            }
        } catch {
            logError("\(kind.verb) failed \(source.path) -> \(destination.path): \(error)")
            return .failure(transferError(error, kind: kind))
        }

        let attributes = try? fileManager.attributesOfItem(atPath: destination.path)
        let size = (attributes?[.size] as? NSNumber)?.intValue ?? 0
        let modified = (attributes?[.modificationDate] as? Date) ?? Date()

        var destinationIsDirectory: ObjCBool = false
        _ = fileManager.fileExists(atPath: destination.path, isDirectory: &destinationIsDirectory)

        logInfo("\(kind.verb)d \(source.path) -> \(destination.path)")

        let payload: [String: Any] = [
            "sourcePath": source.path,
            "destinationPath": destination.path,
            "renamed": renamed,
            "sameVolume": sameVolume,
            "size": size,
            "modifiedEpochMs": Int(modified.timeIntervalSince1970 * 1000),
            "isDirectory": destinationIsDirectory.boolValue,
        ]
        if let receiptPath {
            var receipt = payload
            receipt["phase"] = "completed"
            receipt["requestedSourcePath"] = sourcePath
            receipt["sourceSize"] = journalSourceSize
            receipt["sourceModifiedEpochMs"] = journalSourceModifiedEpochMs
            receipt["sourceDevice"] = journalSourceDevice
            receipt["sourceInode"] = journalSourceInode
            do {
                try writeTransferReceipt(receipt, path: receiptPath)
            } catch {
                // The move already succeeded; the prepared receipt still gives
                // recovery the exact destination to verify without guessing.
                logWarning("Could not finish move receipt: \(error)")
            }
        }
        return .success(payload)
    }

    private func writeTransferReceipt(_ payload: [String: Any], path: String) throws {
        let data = try JSONSerialization.data(withJSONObject: payload)
        try data.write(to: URL(fileURLWithPath: path), options: .atomic)
    }

    /// Copied descendants need independent metadata identities, not just the
    /// directory's own stamp. Original files and their organization stay put.
    private func stampCopiedItem(_ destination: URL, recursively: Bool) {
        let fileManager = FileManager.default
        func stamp(_ url: URL) {
            let attributes = try? fileManager.attributesOfItem(atPath: url.path)
            let previous = (attributes?[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
            let timestamp = max(Date().timeIntervalSince1970, previous + 0.002)
            try? fileManager.setAttributes([.modificationDate: Date(timeIntervalSince1970: timestamp)], ofItemAtPath: url.path)
        }
        stamp(destination)
        if recursively, let enumerator = fileManager.enumerator(at: destination,
            includingPropertiesForKeys: [.isRegularFileKey], options: []) {
            for case let url as URL in enumerator {
                if (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true {
                    stamp(url)
                }
            }
        }
    }

    /// Finds the first unused "name 2.ext", "name 3.ext", … next to `url`,
    /// matching Finder's keep-both convention. Returns nil if the suffixes are
    /// exhausted.
    private func uniqueDestination(for url: URL) -> URL? {
        let fileManager = FileManager.default
        guard fileManager.fileExists(atPath: url.path) else { return url }

        let directory = url.deletingLastPathComponent()
        let ext = url.pathExtension
        let base = url.deletingPathExtension().lastPathComponent

        for suffix in 2...1000 {
            let name = ext.isEmpty ? "\(base) \(suffix)" : "\(base) \(suffix).\(ext)"
            let candidate = directory.appendingPathComponent(name)
            if !fileManager.fileExists(atPath: candidate.path) {
                return candidate
            }
        }
        return nil
    }

    private func volumeIdentifier(of url: URL) -> NSObject? {
        guard let values = try? url.resourceValues(forKeys: [.volumeIdentifierKey]) else {
            return nil
        }
        return values.volumeIdentifier as? NSObject
    }

    private func isSameVolume(_ lhs: URL, _ rhs: URL) -> Bool {
        guard let lhsVolume = volumeIdentifier(of: lhs),
              let rhsVolume = volumeIdentifier(of: rhs) else {
            return false
        }
        return lhsVolume.isEqual(rhsVolume)
    }

    private func transferError(_ error: Error, kind: TransferKind) -> FlutterError {
        let nsError = error as NSError
        let code: String
        switch nsError.code {
        case NSFileWriteNoPermissionError, NSFileReadNoPermissionError:
            code = "BOOKMARK_ACCESS"
        case NSFileWriteOutOfSpaceError:
            code = "INSUFFICIENT_SPACE"
        case NSFileNoSuchFileError, NSFileReadNoSuchFileError:
            code = "SOURCE_NOT_FOUND"
        case NSFileWriteFileExistsError:
            code = "DESTINATION_EXISTS"
        default:
            code = kind.failureCode
        }

        return FlutterError(code: code,
                           message: "\(kind.verb) failed: \(error.localizedDescription)",
                           details: nil)
    }

    // MARK: - Trash

    /// Moves a file or directory to the Trash (recoverable), running the
    /// operation inside security-scoped access to the enclosing bookmarked
    /// directory when a bookmark is provided.
    private func handleMoveToTrash(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
        guard let args = call.arguments as? [String: Any],
              let path = args["path"] as? String else {
            logError("Invalid arguments for moveToTrash")
            result(FlutterError(code: "INVALID_ARGUMENTS",
                               message: "Path is required",
                               details: nil))
            return
        }

        fileOperationQueue.async { [self] in
            let response = self.moveItemToTrash(
                path: path,
                bookmarkData: args["bookmarkData"] as? String
            )
            self.replyOnMain(result, value: response)
        }
    }

    private func moveItemToTrash(path: String, bookmarkData: String?) -> Any {
        let scopes = ScopedAccess()
        defer { scopes.endAll() }
        scopes.begin(bookmarkData, label: "enclosing directory") { self.logWarning($0) }

        let fileURL = URL(fileURLWithPath: path)
        guard FileManager.default.fileExists(atPath: path) else {
            return FlutterError(
                code: "NOT_FOUND",
                message: "File does not exist: \(path)",
                details: nil
            )
        }

        do {
            var resultingURL: NSURL?
            try FileManager.default.trashItem(at: fileURL, resultingItemURL: &resultingURL)
            logInfo("Moved item to Trash: \(path)")
            return resultingURL?.path ?? path
        } catch {
            logError("Failed to move item to Trash \(path): \(error)")
            let message = error.localizedDescription.lowercased()
            let code = (message.contains("permission") || message.contains("not permitted"))
                ? "BOOKMARK_ACCESS"
                : "TRASH_FAILED"
            return FlutterError(
                code: code,
                message: "Failed to move item to Trash: \(error.localizedDescription)",
                details: nil
            )
        }
    }

    private func handleCreateBookmark(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
        guard let args = call.arguments as? [String: Any],
              let directoryPath = args["directoryPath"] as? String else {
            logError("Invalid arguments for createBookmark")
            result(FlutterError(code: "INVALID_ARGUMENTS",
                               message: "Directory path is required",
                               details: nil))
            return
        }

        do {
            let bookmarkData = try createBookmark(for: directoryPath)
            let base64String = bookmarkData.base64EncodedString()
            logInfo("Successfully created bookmark for path: \(directoryPath)")
            result(base64String)
        } catch {
            logError("Failed to create bookmark for path \(directoryPath): \(error)")
            result(FlutterError(code: "BOOKMARK_CREATION_FAILED",
                               message: "Failed to create bookmark: \(error.localizedDescription)",
                               details: nil))
        }
    }

    private func handleSelectDirectoryAndCreateBookmark(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
        let args = call.arguments as? [String: Any]
        let initialDirectoryPath = args?["initialDirectoryPath"] as? String

        do {
            let resultData = try selectDirectoryAndCreateBookmark(initialDirectoryPath: initialDirectoryPath)
            logInfo("Successfully selected directory and created bookmark")
            result(resultData)
        } catch {
            logError("Failed to select directory and create bookmark: \(error)")
            result(FlutterError(code: "DIRECTORY_SELECTION_FAILED",
                               message: "Failed to select directory and create bookmark: \(error.localizedDescription)",
                               details: nil))
        }
    }

    private func handleResolveBookmark(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
        guard let bookmarkData = bookmarkData(from: call, method: "resolveBookmark", result: result) else {
            return
        }

        bookmarkWorkQueue.async { [self] in
            do {
                let resolution = try self.bookmarkResolver(bookmarkData)
                self.logStaleBookmarkIfNeeded(resolution, operation: "resolve")
                self.replyOnMain(result, value: resolution.resolvedPath)
            } catch {
                self.logError("Failed to resolve bookmark: \(error)")
                self.replyOnMain(
                    result,
                    value: FlutterError(
                        code: "BOOKMARK_RESOLUTION_FAILED",
                        message: "Failed to resolve bookmark: \(error.localizedDescription)",
                        details: nil
                    )
                )
            }
        }
    }

    private func handleInspectBookmark(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
        guard let bookmarkData = bookmarkData(from: call, method: "inspectBookmark", result: result) else {
            return
        }

        bookmarkWorkQueue.async { [self] in
            do {
                let resolution = try self.bookmarkResolver(bookmarkData)
                self.logStaleBookmarkIfNeeded(resolution, operation: "inspect")
                self.replyOnMain(result, value: [
                    "resolvedPath": resolution.resolvedPath,
                    "isStale": resolution.isStale,
                ])
            } catch {
                self.logError("Failed to inspect bookmark: \(error)")
                self.replyOnMain(
                    result,
                    value: FlutterError(
                        code: "BOOKMARK_RESOLUTION_FAILED",
                        message: "Failed to resolve bookmark: \(error.localizedDescription)",
                        details: nil
                    )
                )
            }
        }
    }

    private func handleStartAccessingBookmark(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
        guard let bookmarkData = bookmarkData(from: call, method: "startAccessingBookmark", result: result) else {
            return
        }

        bookmarkWorkQueue.async { [self] in
            do {
                let resolvedPath = try self.startAccessingBookmark(bookmarkData)
                self.replyOnMain(result, value: resolvedPath)
            } catch {
                self.logError("Failed to start accessing bookmark: \(error)")
                self.replyOnMain(
                    result,
                    value: FlutterError(
                        code: "START_ACCESS_FAILED",
                        message: "Failed to start accessing bookmark: \(error.localizedDescription)",
                        details: nil
                    )
                )
            }
        }
    }

    private func handleStopAccessingBookmark(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
        guard let bookmarkData = bookmarkData(from: call, method: "stopAccessingBookmark", result: result) else {
            return
        }

        bookmarkWorkQueue.async { [self] in
            do {
                try self.stopAccessingBookmark(bookmarkData)
                self.replyOnMain(result, value: nil)
            } catch {
                self.logError("Failed to stop accessing bookmark: \(error)")
                self.replyOnMain(
                    result,
                    value: FlutterError(
                        code: "STOP_ACCESS_FAILED",
                        message: "Failed to stop accessing bookmark: \(error.localizedDescription)",
                        details: nil
                    )
                )
            }
        }
    }

    private func handleIsBookmarkValid(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
        guard let bookmarkData = bookmarkData(from: call, method: "isBookmarkValid", result: result) else {
            return
        }

        bookmarkWorkQueue.async { [self] in
            do {
                let resolution = try self.bookmarkResolver(bookmarkData)
                self.logStaleBookmarkIfNeeded(resolution, operation: "validate")
                self.replyOnMain(result, value: !resolution.isStale)
            } catch {
                self.logError("Error checking bookmark validity: \(error)")
                self.replyOnMain(result, value: false)
            }
        }
    }

    private func bookmarkData(
        from call: FlutterMethodCall,
        method: String,
        result: @escaping FlutterResult
    ) -> Data? {
        guard let args = call.arguments as? [String: Any],
              let bookmarkDataString = args["bookmarkData"] as? String else {
            logError("Invalid arguments for \(method)")
            result(FlutterError(
                code: "INVALID_ARGUMENTS",
                message: "Bookmark data is required",
                details: nil
            ))
            return nil
        }

        guard let bookmarkData = Data(base64Encoded: bookmarkDataString) else {
            logError("Invalid base64 bookmark data")
            if method == "isBookmarkValid" {
                result(false)
            } else {
                result(FlutterError(
                    code: "INVALID_BOOKMARK_DATA",
                    message: "Bookmark data is not valid base64",
                    details: nil
                ))
            }
            return nil
        }
        return bookmarkData
    }

    private func createBookmark(for directoryPath: String) throws -> Data {
        let url = URL(fileURLWithPath: directoryPath)

        // Both registered directories and user-selected lookup images need
        // persistent access in the sandbox.
        guard FileManager.default.fileExists(atPath: directoryPath) else {
            throw NSError(domain: "BookmarkHandler",
                          code: 1,
                          userInfo: [NSLocalizedDescriptionKey: "Resource does not exist"])
        }

        // Create security-scoped bookmark
        let bookmarkData = try url.bookmarkData(options: .withSecurityScope,
                                                includingResourceValuesForKeys: nil,
                                                relativeTo: nil)
        return bookmarkData
    }

    private func selectDirectoryAndCreateBookmark(initialDirectoryPath: String?) throws -> [String: Any] {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.message = "Select a directory to grant access"
        panel.prompt = "Select"

        // Set initial directory if provided
        if let initialPath = initialDirectoryPath {
            let initialURL = URL(fileURLWithPath: initialPath)
            panel.directoryURL = initialURL
        }

        // Run the panel
        let response = panel.runModal()
        guard response == .OK, let selectedURL = panel.url else {
            throw NSError(domain: "BookmarkHandler",
                          code: 2,
                          userInfo: [NSLocalizedDescriptionKey: "User cancelled directory selection or no directory selected"])
        }

        // Verify it's a directory
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: selectedURL.path, isDirectory: &isDirectory),
              isDirectory.boolValue else {
            throw NSError(domain: "BookmarkHandler",
                          code: 3,
                          userInfo: [NSLocalizedDescriptionKey: "Selected item is not a directory"])
        }

        // Create security-scoped bookmark from the selected URL
        let bookmarkData = try selectedURL.bookmarkData(options: .withSecurityScope,
                                                        includingResourceValuesForKeys: nil,
                                                        relativeTo: nil)

        let base64String = bookmarkData.base64EncodedString()

        return [
            "directoryPath": selectedURL.path,
            "bookmarkData": base64String
        ]
    }

    static func resolveBookmarkData(_ bookmarkData: Data) throws -> BookmarkResolution {
        var isStale = false
        let url = try URL(resolvingBookmarkData: bookmarkData,
                           options: .withSecurityScope,
                           relativeTo: nil,
                           bookmarkDataIsStale: &isStale)
        return BookmarkResolution(resolvedPath: url.path, isStale: isStale)
    }

    private func startAccessingBookmark(_ bookmarkData: Data) throws -> String {
        return try accessRegistry.acquire(bookmarkData.base64EncodedString())
    }

    private func stopAccessingBookmark(_ bookmarkData: Data) throws {
        accessRegistry.release(bookmarkData.base64EncodedString())
    }

    private func logStaleBookmarkIfNeeded(_ resolution: BookmarkResolution, operation: String) {
        if resolution.isStale {
            logWarning("Bookmark was stale during \(operation)")
        }
    }

    private func replyOnMain(_ result: @escaping FlutterResult, value: Any?) {
        DispatchQueue.main.async {
            result(value)
        }
    }

    private func logInfo(_ message: String) {
        print("[BookmarkHandler] INFO: \(message)")
    }

    private func logWarning(_ message: String) {
        print("[BookmarkHandler] WARNING: \(message)")
    }

    private func logError(_ message: String) {
        print("[BookmarkHandler] ERROR: \(message)")
    }
}
