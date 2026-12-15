import Foundation

public enum SafeFileMoveError: Error, LocalizedError {
    case invalidDestination(URL)
    case movingIntoSelfOrDescendant(source: URL, destination: URL)

    public var errorDescription: String? {
        switch self {
        case .invalidDestination(let url):
            return "Destination is not a valid directory: \(url.path)"
        case .movingIntoSelfOrDescendant(let source, let destination):
            return "Cannot move \(source.lastPathComponent) into \(destination.path)"
        }
    }
}

public enum SafeFileMover {
    private static let moveQueue = DispatchQueue(
        label: "com.cascadedrop.safe-file-mover",
        qos: .userInitiated
    )

    /// Returns `true` if `destination` is identical to `source` or nested inside `source`.
    public static func isSameOrDescendant(destination: URL, of source: URL) -> Bool {
        let srcPath = source.standardizedFileURL.resolvingSymlinksInPath().path
        let dstPath = destination.standardizedFileURL.resolvingSymlinksInPath().path
        if srcPath == dstPath {
            return true
        }
        let prefix = srcPath.hasSuffix("/") ? srcPath : srcPath + "/"
        return dstPath.hasPrefix(prefix)
    }

    /// Computes a collision-free destination URL in `destinationDirectory`
    /// using sequential numbering (`Name 2.ext`, `Name 3.ext`, ...).
    public static func uniqueDestinationURL(
        for sourceURL: URL,
        in destinationDirectory: URL,
        fileManager: FileManager = .default
    ) -> URL {
        let originalName = sourceURL.lastPathComponent
        let initial = destinationDirectory.appendingPathComponent(originalName)
        if !fileManager.fileExists(atPath: initial.path) {
            return initial
        }

        let ext = sourceURL.pathExtension
        let stem = ext.isEmpty
            ? originalName
            : sourceURL.deletingPathExtension().lastPathComponent

        var counter = 2
        while true {
            let candidateName = ext.isEmpty ? "\(stem) \(counter)" : "\(stem) \(counter).\(ext)"
            let candidate = destinationDirectory.appendingPathComponent(candidateName)
            if !fileManager.fileExists(atPath: candidate.path) {
                return candidate
            }
            counter += 1
        }
    }

    /// Asynchronously moves one or more file/folder URLs into `destinationDirectory`
    /// without overwriting existing items.
    public static func moveItems(
        _ items: [URL],
        to destinationDirectory: URL,
        completion: @escaping @Sendable (Result<[URL], Error>) -> Void
    ) {
        moveQueue.async {
            let fm = FileManager.default
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: destinationDirectory.path, isDirectory: &isDir),
                  isDir.boolValue else {
                completion(.failure(SafeFileMoveError.invalidDestination(destinationDirectory)))
                return
            }

            var movedURLs: [URL] = []
            movedURLs.reserveCapacity(items.count)

            do {
                let normalizedDest = destinationDirectory.standardizedFileURL
                for source in items {
                    let normalizedSource = source.standardizedFileURL
                    if isSameOrDescendant(destination: normalizedDest, of: normalizedSource) {
                        throw SafeFileMoveError.movingIntoSelfOrDescendant(
                            source: normalizedSource,
                            destination: normalizedDest
                        )
                    }
                    // Already in destination directory -> treat as no-op
                    if normalizedSource.deletingLastPathComponent().standardizedFileURL == normalizedDest {
                        movedURLs.append(normalizedSource)
                        continue
                    }

                    let targetURL = uniqueDestinationURL(
                        for: normalizedSource,
                        in: normalizedDest,
                        fileManager: fm
                    )
                    try fm.moveItem(at: normalizedSource, to: targetURL)
                    movedURLs.append(targetURL)
                }
                completion(.success(movedURLs))
            } catch {
                completion(.failure(error))
            }
        }
    }

    /// Asynchronously restores previously moved files back to their original directories
    /// without overwriting any newly created files.
    public static func restoreMovedPairs(
        _ pairs: [MovedItemPair],
        completion: @escaping @Sendable (Result<[URL], Error>) -> Void
    ) {
        moveQueue.async {
            let fm = FileManager.default
            var restoredURLs: [URL] = []
            restoredURLs.reserveCapacity(pairs.count)

            do {
                for pair in pairs {
                    let currentURL = pair.movedURL.standardizedFileURL
                    guard fm.fileExists(atPath: currentURL.path) else { continue }

                    let originalDir = pair.originalURL.deletingLastPathComponent().standardizedFileURL
                    var isDir: ObjCBool = false
                    guard fm.fileExists(atPath: originalDir.path, isDirectory: &isDir),
                          isDir.boolValue else {
                        throw SafeFileMoveError.invalidDestination(originalDir)
                    }

                    if currentURL.deletingLastPathComponent().standardizedFileURL == originalDir,
                       currentURL.lastPathComponent == pair.originalURL.lastPathComponent {
                        restoredURLs.append(currentURL)
                        continue
                    }

                    let targetURL = uniqueDestinationURL(
                        for: pair.originalURL.standardizedFileURL,
                        in: originalDir,
                        fileManager: fm
                    )
                    try fm.moveItem(at: currentURL, to: targetURL)
                    restoredURLs.append(targetURL)
                }
                completion(.success(restoredURLs))
            } catch {
                completion(.failure(error))
            }
        }
    }
}
