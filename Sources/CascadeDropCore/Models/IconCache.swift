import AppKit
import UniformTypeIdentifiers

@MainActor
public final class IconCache {
    public static let shared = IconCache()

    private let cache = NSCache<NSString, NSImage>()

    public init(countLimit: Int = 128) {
        cache.countLimit = countLimit
    }

    public func rowIcon(for node: FileNode) -> NSImage {
        rowIcon(utTypeIdentifier: node.utTypeIdentifier, isDirectory: node.isDirectory)
    }

    public func rowIcon(for url: URL) -> NSImage {
        let isDir = (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
        let utID: String
        if isDir {
            utID = UTType.folder.identifier
        } else if let extType = UTType(filenameExtension: url.pathExtension.lowercased()) {
            utID = extType.identifier
        } else {
            utID = UTType.data.identifier
        }
        return rowIcon(utTypeIdentifier: utID, isDirectory: isDir)
    }

    public func rowIcon(utTypeIdentifier: String, isDirectory: Bool) -> NSImage {
        let keyString = isDirectory ? "row:public.folder" : "row:\(utTypeIdentifier)"
        let key = keyString as NSString
        if let cached = cache.object(forKey: key) {
            return cached
        }
        let type = isDirectory ? UTType.folder : (UTType(utTypeIdentifier) ?? UTType.data)
        let rawIcon = NSWorkspace.shared.icon(for: type)
        let resized = resizedImage(rawIcon, to: NSSize(width: 16, height: 16))
        cache.setObject(resized, forKey: key)
        return resized
    }

    public func badgeIcon(for url: URL) -> NSImage {
        let isDir = (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
        let utID: String
        if isDir {
            utID = UTType.folder.identifier
        } else if let extType = UTType(filenameExtension: url.pathExtension.lowercased()) {
            utID = extType.identifier
        } else {
            utID = UTType.data.identifier
        }
        return badgeIcon(utTypeIdentifier: utID, isDirectory: isDir)
    }

    public func badgeIcon(utTypeIdentifier: String, isDirectory: Bool) -> NSImage {
        let keyString = isDirectory ? "badge:public.folder" : "badge:\(utTypeIdentifier)"
        let key = keyString as NSString
        if let cached = cache.object(forKey: key) {
            return cached
        }
        let type = isDirectory ? UTType.folder : (UTType(utTypeIdentifier) ?? UTType.data)
        let rawIcon = NSWorkspace.shared.icon(for: type)
        let resized = resizedImage(rawIcon, to: NSSize(width: 24, height: 24))
        cache.setObject(resized, forKey: key)
        return resized
    }

    public func clear() {
        cache.removeAllObjects()
    }

    private func resizedImage(_ image: NSImage, to size: NSSize) -> NSImage {
        let target = NSImage(size: size)
        target.lockFocus()
        NSGraphicsContext.current?.imageInterpolation = .high
        image.draw(
            in: NSRect(origin: .zero, size: size),
            from: NSRect(origin: .zero, size: image.size),
            operation: .copy,
            fraction: 1.0
        )
        target.unlockFocus()
        return target
    }
}
