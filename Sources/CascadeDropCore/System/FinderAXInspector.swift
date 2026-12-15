import AppKit
import ApplicationServices

/// Debounced Accessibility inspector that resolves Finder / Desktop folders under the cursor
/// ONLY after cursor movement slows/settles (`~100ms`), preventing per-pixel IPC overhead.
@MainActor
public final class FinderAXInspector {
    private let axQueue = DispatchQueue(
        label: "com.cascadedrop.ax-inspector",
        qos: .userInteractive
    )
    private var debounceWorkItem: DispatchWorkItem?
    private var inspectionGeneration: UInt64 = 0

    public init() {}

    public static var isAccessibilityTrusted: Bool {
        AXIsProcessTrusted()
    }

    /// Checks Full Disk Access silently without probing user folders (Desktop/Documents/Downloads),
    /// so no folder-specific TCC prompt is ever triggered.
    public static var hasFullDiskAccess: Bool {
        let probePaths = [
            "/Library/Application Support/com.apple.TCC/TCC.db",
            NSHomeDirectory() + "/Library/Application Support/com.apple.TCC/TCC.db",
            NSHomeDirectory() + "/Library/Safari/Bookmarks.plist"
        ]
        for path in probePaths {
            let fd = Darwin.open(path, O_RDONLY)
            if fd >= 0 {
                Darwin.close(fd)
                return true
            }
            if errno == EPERM || errno == EACCES {
                return false
            }
        }
        return false
    }

    public static var hasAllRecommendedPermissions: Bool {
        isAccessibilityTrusted && hasFullDiskAccess
    }

    @discardableResult
    public static func checkAccessibilityTrusted(prompt: Bool) -> Bool {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        let options = [key: prompt] as CFDictionary
        return AXIsProcessTrustedWithOptions(options)
    }

    /// Cancels any queued debounced lookup immediately (called on mouseUp / cancel / idle).
    public func cancelPendingInspection() {
        inspectionGeneration &+= 1
        debounceWorkItem?.cancel()
        debounceWorkItem = nil
    }

    /// Schedules an Accessibility lookup after `CascadeMetrics.axDebounceDelay` (~100ms)
    /// of cursor settling.
    public func scheduleInspection(
        at cocoaScreenPoint: CGPoint,
        completion: @escaping @MainActor (RootFolderTarget?) -> Void
    ) {
        guard Self.isAccessibilityTrusted else {
            completion(nil)
            return
        }

        debounceWorkItem?.cancel()
        inspectionGeneration &+= 1
        let gen = inspectionGeneration

        // Primary display maxY converts between Cocoa (bottom-left) and AX/CG (top-left).
        let primaryMaxY = NSScreen.screens.first?.frame.maxY ?? NSScreen.main?.frame.maxY ?? 0
        let axPoint = CGPoint(x: cocoaScreenPoint.x, y: primaryMaxY - cocoaScreenPoint.y)

        let item = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.axQueue.async {
                let target = Self.inspectFinderFolder(atAXPoint: axPoint, primaryMaxY: primaryMaxY)
                DispatchQueue.main.async {
                    guard self.inspectionGeneration == gen else { return }
                    completion(target)
                }
            }
        }
        debounceWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + CascadeMetrics.axDebounceDelay, execute: item)
    }

    // MARK: - Accessibility IPC (Background Queue)

    private nonisolated static func inspectFinderFolder(
        atAXPoint axPoint: CGPoint,
        primaryMaxY: CGFloat
    ) -> RootFolderTarget? {
        let systemWide = AXUIElementCreateSystemWide()
        var elementRef: AXUIElement?
        let err = AXUIElementCopyElementAtPosition(
            systemWide,
            Float(axPoint.x),
            Float(axPoint.y),
            &elementRef
        )
        guard err == .success, let hitElement = elementRef else {
            return nil
        }

        // Verify the element belongs to Finder
        var pid: pid_t = 0
        guard AXUIElementGetPid(hitElement, &pid) == .success,
              let app = NSRunningApplication(processIdentifier: pid),
              app.bundleIdentifier == "com.apple.finder" else {
            return nil
        }

        // Walk up a few parent levels in case the hit element is the icon label or image cell
        var candidate: AXUIElement? = hitElement
        for _ in 0..<4 {
            guard let el = candidate else { break }
            if let folderURL = extractFolderURL(from: el) {
                let rect = extractCocoaRect(from: el, primaryMaxY: primaryMaxY)
                    ?? CGRect(x: axPoint.x - 32, y: (primaryMaxY - axPoint.y) - 32, width: 64, height: 64)
                return RootFolderTarget(url: folderURL, screenRect: rect)
            }
            candidate = copyParent(of: el)
        }
        return nil
    }

    private nonisolated static func extractFolderURL(from element: AXUIElement) -> URL? {
        var value: CFTypeRef?
        let status = AXUIElementCopyAttributeValue(element, kAXURLAttribute as CFString, &value)
        guard status == .success, let rawValue = value else {
            return nil
        }

        let resolvedURL: URL?
        if let url = rawValue as? URL {
            resolvedURL = url
        } else if let str = rawValue as? String {
            resolvedURL = URL(string: str)
        } else {
            resolvedURL = nil
        }

        guard let fileURL = resolvedURL, fileURL.isFileURL else {
            return nil
        }

        let resourceValues = try? fileURL.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey])
        guard resourceValues?.isDirectory == true, resourceValues?.isPackage != true else {
            return nil
        }
        return fileURL
    }

    private nonisolated static func extractCocoaRect(
        from element: AXUIElement,
        primaryMaxY: CGFloat
    ) -> CGRect? {
        var posRef: CFTypeRef?
        var sizeRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXPositionAttribute as CFString, &posRef) == .success,
              AXUIElementCopyAttributeValue(element, kAXSizeAttribute as CFString, &sizeRef) == .success,
              let posVal = posRef,
              let sizeVal = sizeRef,
              CFGetTypeID(posVal) == AXValueGetTypeID(),
              CFGetTypeID(sizeVal) == AXValueGetTypeID() else {
            return nil
        }

        var pos = CGPoint.zero
        var size = CGSize.zero
        guard AXValueGetValue(posVal as! AXValue, .cgPoint, &pos),
              AXValueGetValue(sizeVal as! AXValue, .cgSize, &size),
              size.width > 0, size.height > 0 else {
            return nil
        }

        let cocoaY = primaryMaxY - (pos.y + size.height)
        return CGRect(x: pos.x, y: cocoaY, width: size.width, height: size.height)
    }

    private nonisolated static func copyParent(of element: AXUIElement) -> AXUIElement? {
        var parentRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXParentAttribute as CFString, &parentRef) == .success,
              let parent = parentRef,
              CFGetTypeID(parent) == AXUIElementGetTypeID() else {
            return nil
        }
        return (parent as! AXUIElement)
    }
}
