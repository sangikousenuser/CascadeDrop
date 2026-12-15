import AppKit
import CoreGraphics
import Foundation

public struct MovedItemPair: Sendable, Equatable {
    public let originalURL: URL
    public let movedURL: URL

    public init(originalURL: URL, movedURL: URL) {
        self.originalURL = originalURL
        self.movedURL = movedURL
    }
}

public struct MoveUndoRecord: Sendable, Equatable {
    public let pairs: [MovedItemPair]
    public let timestamp: Date

    public init(pairs: [MovedItemPair], timestamp: Date = Date()) {
        self.pairs = pairs
        self.timestamp = timestamp
    }

    public var primaryDisplayName: String {
        pairs.first?.originalURL.lastPathComponent ?? ""
    }
}

public struct UndoRestoreResult: Sendable, Equatable {
    public let restoredURLs: [URL]
    public let originalPrimaryName: String

    public init(restoredURLs: [URL], originalPrimaryName: String) {
        self.restoredURLs = restoredURLs
        self.originalPrimaryName = originalPrimaryName
    }
}

/// Manages the undo stack of files moved by CascadeDrop and installs a lightweight
/// `CGEventTap` for `⌘Z` **only while the undo stack is non-empty** (0.0% idle CPU when empty).
/// Only intercepts `⌘Z` when Finder/Desktop (or CascadeDrop itself) is frontmost so normal
/// undo in editors and other apps is never affected.
@MainActor
public final class MoveUndoManager {
    public typealias RestoreHandler = @Sendable (
        _ pairs: [MovedItemPair],
        _ completion: @escaping @Sendable (Result<[URL], Error>) -> Void
    ) -> Void

    private static let maxStackDepth = 20

    private var undoStack: [MoveUndoRecord] = []
    private let restoreHandler: RestoreHandler
    private var isRestoring = false

    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var fallbackGlobalMonitor: Any?
    private var isHotkeyMonitoringAllowed = true

    public var onStackChanged: (() -> Void)?
    public var onUndoCompleted: ((UndoRestoreResult) -> Void)?

    public var canUndo: Bool { !undoStack.isEmpty }
    public var latestRecord: MoveUndoRecord? { undoStack.last }

    public init(
        restoreHandler: @escaping RestoreHandler = { pairs, completion in
            SafeFileMover.restoreMovedPairs(pairs, completion: completion)
        }
    ) {
        self.restoreHandler = restoreHandler
    }

    public func setHotkeyMonitoringAllowed(_ allowed: Bool) {
        isHotkeyMonitoringAllowed = allowed
        syncHotkeyMonitor()
    }

    public func recordMove(pairs: [MovedItemPair]) {
        guard !pairs.isEmpty else { return }
        undoStack.append(MoveUndoRecord(pairs: pairs))
        if undoStack.count > Self.maxStackDepth {
            undoStack.removeFirst(undoStack.count - Self.maxStackDepth)
        }
        syncHotkeyMonitor()
        onStackChanged?()
    }

    public func clear() {
        undoStack.removeAll()
        syncHotkeyMonitor()
        onStackChanged?()
    }

    /// Undoes the most recent CascadeDrop move. Returns `true` if an undo operation started.
    @discardableResult
    public func undoLastMove() -> Bool {
        guard !isRestoring else { return false }

        // Pop records until we find one with at least one existing moved file
        var candidate: MoveUndoRecord?
        while let record = undoStack.popLast() {
            let existing = record.pairs.filter { FileManager.default.fileExists(atPath: $0.movedURL.path) }
            if !existing.isEmpty {
                candidate = MoveUndoRecord(pairs: existing, timestamp: record.timestamp)
                break
            }
        }

        syncHotkeyMonitor()
        onStackChanged?()

        guard let recordToUndo = candidate else { return false }

        isRestoring = true
        let primaryName = recordToUndo.primaryDisplayName
        restoreHandler(recordToUndo.pairs) { [weak self] result in
            DispatchQueue.main.async {
                guard let self else { return }
                self.isRestoring = false
                if case .success(let restored) = result, !restored.isEmpty {
                    self.onUndoCompleted?(
                        UndoRestoreResult(restoredURLs: restored, originalPrimaryName: primaryName)
                    )
                }
            }
        }
        return true
    }

    // MARK: - Zero-Idle-CPU Global Cmd+Z Monitor (Active ONLY When Stack Non-Empty)

    private func syncHotkeyMonitor() {
        if isHotkeyMonitoringAllowed && !undoStack.isEmpty {
            installHotkeyMonitorIfNeeded()
        } else {
            removeHotkeyMonitor()
        }
    }

    private func installHotkeyMonitorIfNeeded() {
        guard eventTap == nil && fallbackGlobalMonitor == nil else { return }

        let mask = CGEventMask(1 << CGEventType.keyDown.rawValue)
        let refcon = Unmanaged.passUnretained(self).toOpaque()

        if let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: { _, type, event, userInfo in
                guard let userInfo else { return Unmanaged.passUnretained(event) }
                let manager = Unmanaged<MoveUndoManager>.fromOpaque(userInfo).takeUnretainedValue()

                if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                    if let tap = manager.eventTap {
                        CGEvent.tapEnable(tap: tap, enable: true)
                    }
                    return Unmanaged.passUnretained(event)
                }

                guard type == .keyDown else {
                    return Unmanaged.passUnretained(event)
                }

                // Match Cmd+Z (US virtual keyCode 6) with no Shift/Option/Control modifiers
                let keyCode = event.getIntegerValueField(.keyboardEventKeycode)
                let flags = event.flags.intersection([.maskCommand, .maskShift, .maskAlternate, .maskControl])
                guard keyCode == 6, flags == .maskCommand else {
                    return Unmanaged.passUnretained(event)
                }

                // Only intercept when Finder (Desktop/Finder) or CascadeDrop itself is frontmost
                guard MoveUndoManager.shouldInterceptCmdZForFrontmostApp() else {
                    return Unmanaged.passUnretained(event)
                }

                // Only consume if we still have a valid undoable move
                let consumed = MainActor.assumeIsolated {
                    manager.undoLastMove()
                }
                return consumed ? nil : Unmanaged.passUnretained(event)
            },
            userInfo: refcon
        ) {
            let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
            CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
            CGEvent.tapEnable(tap: tap, enable: true)
            self.eventTap = tap
            self.runLoopSource = source
            return
        }

        // Fallback passive monitor if event tap cannot be created
        fallbackGlobalMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.keyDown]) { [weak self] event in
            let flags = event.modifierFlags.intersection([.command, .shift, .option, .control])
            guard event.keyCode == 6, flags == .command else { return }
            guard MoveUndoManager.shouldInterceptCmdZForFrontmostApp() else { return }
            Task { @MainActor in
                _ = self?.undoLastMove()
            }
        }
    }

    private func removeHotkeyMonitor() {
        if let source = runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
            runLoopSource = nil
        }
        if let tap = eventTap {
            CGEvent.tapEnable(tap: tap, enable: false)
            CFMachPortInvalidate(tap)
            eventTap = nil
        }
        if let fallbackGlobalMonitor {
            NSEvent.removeMonitor(fallbackGlobalMonitor)
            self.fallbackGlobalMonitor = nil
        }
    }

    private nonisolated static func shouldInterceptCmdZForFrontmostApp() -> Bool {
        guard let bundleID = NSWorkspace.shared.frontmostApplication?.bundleIdentifier else {
            return false
        }
        return bundleID == "com.apple.finder" || bundleID == AppBundleBuilder.bundleIdentifier
    }
}
