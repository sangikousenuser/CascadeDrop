import Foundation
import UniformTypeIdentifiers

public struct FileNode: Sendable, Equatable, Hashable {
    public let url: URL
    public let name: String
    public let isDirectory: Bool
    public let modificationDate: Date?
    public let utTypeIdentifier: String

    public init(
        url: URL,
        name: String? = nil,
        isDirectory: Bool,
        modificationDate: Date? = nil,
        utTypeIdentifier: String? = nil
    ) {
        self.url = url
        self.name = name ?? url.lastPathComponent
        self.isDirectory = isDirectory
        self.modificationDate = modificationDate
        if let utTypeIdentifier {
            self.utTypeIdentifier = utTypeIdentifier
        } else if isDirectory {
            self.utTypeIdentifier = UTType.folder.identifier
        } else {
            let ext = url.pathExtension.lowercased()
            if !ext.isEmpty, let type = UTType(filenameExtension: ext) {
                self.utTypeIdentifier = type.identifier
            } else {
                self.utTypeIdentifier = UTType.data.identifier
            }
        }
    }

    /// Folders first (natural ascending), then files (modification date descending).
    public static func sort(_ nodes: [FileNode]) -> [FileNode] {
        nodes.sorted { lhs, rhs in
            if lhs.isDirectory != rhs.isDirectory {
                return lhs.isDirectory
            }
            if lhs.isDirectory {
                return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
            }
            let lhsDate = lhs.modificationDate ?? .distantPast
            let rhsDate = rhs.modificationDate ?? .distantPast
            if lhsDate != rhsDate {
                return lhsDate > rhsDate
            }
            return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
        }
    }
}

public final class ShortDateFormatter {
    @MainActor
    public static let shared = ShortDateFormatter()

    private let formatter: DateFormatter

    private init() {
        let df = DateFormatter()
        let lang = L10n.currentLanguage
        df.locale = L10n.currentLocale
        if lang == .en {
            df.dateFormat = "d MMM"
        } else {
            df.setLocalizedDateFormatFromTemplate("dMMM")
        }
        self.formatter = df
    }

    @MainActor
    public func string(from date: Date?) -> String {
        guard let date else { return "" }
        return formatter.string(from: date)
    }
}

public protocol DirectoryListingProvider: AnyObject {
    func loadContents(of directoryURL: URL, completion: @escaping @Sendable (Result<[FileNode], Error>) -> Void)
}

public final class FileSystemDirectoryProvider: DirectoryListingProvider, @unchecked Sendable {
    public static let shared = FileSystemDirectoryProvider()

    private let ioQueue = DispatchQueue(
        label: "com.cascadedrop.directory-listing",
        qos: .userInteractive,
        attributes: .concurrent
    )

    public init() {}

    public func loadContents(
        of directoryURL: URL,
        completion: @escaping @Sendable (Result<[FileNode], Error>) -> Void
    ) {
        ioQueue.async {
            let keys: [URLResourceKey] = [.isDirectoryKey, .contentModificationDateKey]
            let options: FileManager.DirectoryEnumerationOptions = [
                .skipsHiddenFiles,
                .skipsPackageDescendants
            ]
            do {
                let urls = try FileManager.default.contentsOfDirectory(
                    at: directoryURL,
                    includingPropertiesForKeys: keys,
                    options: options
                )
                var nodes: [FileNode] = []
                nodes.reserveCapacity(urls.count)
                for itemURL in urls {
                    let values = try? itemURL.resourceValues(forKeys: Set(keys))
                    let isDir = values?.isDirectory ?? false
                    let modDate = values?.contentModificationDate
                    nodes.append(
                        FileNode(
                            url: itemURL,
                            isDirectory: isDir,
                            modificationDate: modDate
                        )
                    )
                }
                let sorted = FileNode.sort(nodes)
                completion(.success(sorted))
            } catch {
                completion(.failure(error))
            }
        }
    }
}
