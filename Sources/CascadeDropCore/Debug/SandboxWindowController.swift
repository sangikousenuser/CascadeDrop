#if DEBUG
import AppKit
import QuartzCore
import UniformTypeIdentifiers

/// In-memory mock directory tree matching the specification's walkthrough:
/// `Clients > Juniper Studio > 2026 > Invoices` with `Invoice December.pdf`.
public final class MockDirectoryProvider: DirectoryListingProvider, @unchecked Sendable {
    private let lock = NSLock()
    private var tree: [URL: [FileNode]] = [:]

    public static let rootClientsURL = URL(fileURLWithPath: "/mock/Desktop/Clients", isDirectory: true)
    public static let rootArchiveURL = URL(fileURLWithPath: "/mock/Desktop/Archive", isDirectory: true)
    public static let mockFileURL = URL(fileURLWithPath: "/mock/Desktop/Invoice December.pdf", isDirectory: false)

    public init() {
        resetTree()
    }

    public func resetTree() {
        lock.lock()
        defer { lock.unlock() }

        let cal = Calendar(identifier: .gregorian)
        func date(_ month: Int, _ day: Int) -> Date {
            cal.date(from: DateComponents(year: 2026, month: month, day: day, hour: 12)) ?? Date()
        }

        let clients = Self.rootClientsURL
        let acme = clients.appendingPathComponent("Acme Corp", isDirectory: true)
        let juniper = clients.appendingPathComponent("Juniper Studio", isDirectory: true)
        let northstar = clients.appendingPathComponent("Northstar Labs", isDirectory: true)
        let studioK = clients.appendingPathComponent("Studio K", isDirectory: true)

        let j2025 = juniper.appendingPathComponent("2025", isDirectory: true)
        let j2026 = juniper.appendingPathComponent("2026", isDirectory: true)
        let jAssets = j2026.appendingPathComponent("Assets", isDirectory: true)
        let jContracts = j2026.appendingPathComponent("Contracts", isDirectory: true)
        let jInvoices = j2026.appendingPathComponent("Invoices", isDirectory: true)

        let archive = Self.rootArchiveURL
        let archive2025 = archive.appendingPathComponent("2025", isDirectory: true)
        let archiveReceipts = archive2025.appendingPathComponent("Receipts", isDirectory: true)

        tree = [
            clients: FileNode.sort([
                FileNode(url: acme, isDirectory: true),
                FileNode(url: juniper, isDirectory: true),
                FileNode(url: northstar, isDirectory: true),
                FileNode(url: studioK, isDirectory: true)
            ]),
            acme: FileNode.sort([
                FileNode(url: acme.appendingPathComponent("Q4 Proposal.pdf"), isDirectory: false, modificationDate: date(11, 18)),
                FileNode(url: acme.appendingPathComponent("Brief.pdf"), isDirectory: false, modificationDate: date(10, 5))
            ]),
            juniper: FileNode.sort([
                FileNode(url: j2025, isDirectory: true),
                FileNode(url: j2026, isDirectory: true)
            ]),
            j2025: FileNode.sort([
                FileNode(url: j2025.appendingPathComponent("Annual Summary 2025.pdf"), isDirectory: false, modificationDate: date(1, 12))
            ]),
            j2026: FileNode.sort([
                FileNode(url: jAssets, isDirectory: true),
                FileNode(url: jContracts, isDirectory: true),
                FileNode(url: jInvoices, isDirectory: true)
            ]),
            jAssets: FileNode.sort([
                FileNode(url: jAssets.appendingPathComponent("Brand Guidelines.pdf"), isDirectory: false, modificationDate: date(11, 20)),
                FileNode(url: jAssets.appendingPathComponent("Logo Kit.zip"), isDirectory: false, modificationDate: date(9, 14))
            ]),
            jContracts: FileNode.sort([
                FileNode(url: jContracts.appendingPathComponent("MSA 2026.pdf"), isDirectory: false, modificationDate: date(10, 28)),
                FileNode(url: jContracts.appendingPathComponent("SOW Phase 2.pdf"), isDirectory: false, modificationDate: date(8, 19))
            ]),
            jInvoices: FileNode.sort([
                FileNode(url: jInvoices.appendingPathComponent("Invoice November.pdf"), isDirectory: false, modificationDate: date(12, 2)),
                FileNode(url: jInvoices.appendingPathComponent("Invoice October.pdf"), isDirectory: false, modificationDate: date(11, 3)),
                FileNode(url: jInvoices.appendingPathComponent("Invoice September.pdf"), isDirectory: false, modificationDate: date(10, 4)),
                FileNode(url: jInvoices.appendingPathComponent("Invoice August.pdf"), isDirectory: false, modificationDate: date(9, 1))
            ]),
            northstar: FileNode.sort([
                FileNode(url: northstar.appendingPathComponent("Roadmap 2026.pdf"), isDirectory: false, modificationDate: date(11, 29))
            ]),
            studioK: [],
            archive: FileNode.sort([
                FileNode(url: archive2025, isDirectory: true)
            ]),
            archive2025: FileNode.sort([
                FileNode(url: archiveReceipts, isDirectory: true)
            ]),
            archiveReceipts: FileNode.sort([
                FileNode(url: archiveReceipts.appendingPathComponent("Receipt Dec.pdf"), isDirectory: false, modificationDate: date(12, 1))
            ])
        ]
    }

    public func loadContents(
        of directoryURL: URL,
        completion: @escaping @Sendable (Result<[FileNode], Error>) -> Void
    ) {
        lock.lock()
        let nodes = tree[directoryURL] ?? []
        lock.unlock()
        completion(.success(nodes))
    }

    public func mockMove(items: [URL], to destinationDirectory: URL) -> [URL] {
        lock.lock()
        defer { lock.unlock() }

        var existing = tree[destinationDirectory] ?? []
        var moved: [URL] = []

        for source in items {
            let ext = source.pathExtension
            let stem = ext.isEmpty ? source.lastPathComponent : source.deletingPathExtension().lastPathComponent
            var candidateName = source.lastPathComponent
            var counter = 2
            while existing.contains(where: { $0.name == candidateName }) {
                candidateName = ext.isEmpty ? "\(stem) \(counter)" : "\(stem) \(counter).\(ext)"
                counter += 1
            }
            let targetURL = destinationDirectory.appendingPathComponent(candidateName)
            existing.append(FileNode(url: targetURL, isDirectory: false, modificationDate: Date()))
            moved.append(targetURL)
        }

        tree[destinationDirectory] = FileNode.sort(existing)
        return moved
    }
}

@MainActor
private final class MockDesktopIconView: NSView {
    let itemURL: URL
    let isFolder: Bool
    private let iconView = NSImageView()
    private let label = NSTextField(labelWithString: "")

    init(url: URL, isFolder: Bool, frame: NSRect) {
        self.itemURL = url
        self.isFolder = isFolder
        super.init(frame: frame)
        wantsLayer = true
        layer?.cornerRadius = 8
        layer?.cornerCurve = .continuous

        let type: UTType = isFolder
            ? .folder
            : (UTType(filenameExtension: url.pathExtension.lowercased()) ?? .pdf)
        iconView.image = NSWorkspace.shared.icon(for: type)
        iconView.imageScaling = .scaleProportionallyUpOrDown
        iconView.frame = NSRect(x: floor((frame.width - 54) * 0.5), y: 26, width: 54, height: 54)
        addSubview(iconView)

        label.stringValue = url.lastPathComponent
        label.font = NSFont.systemFont(ofSize: 11.5, weight: .medium)
        label.textColor = NSColor(white: 1.0, alpha: 0.95)
        label.alignment = .center
        label.lineBreakMode = .byTruncatingMiddle
        label.maximumNumberOfLines = 2
        label.isEditable = false
        label.isBezeled = false
        label.drawsBackground = false
        label.frame = NSRect(x: 2, y: 0, width: frame.width - 4, height: 24)
        addSubview(label)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func setHighlighted(_ highlighted: Bool) {
        layer?.backgroundColor = highlighted
            ? NSColor.controlAccentColor.withAlphaComponent(0.32).cgColor
            : NSColor.clear.cgColor
    }
}

@MainActor
private final class SandboxDesktopView: NSView {
    private let mockProvider = MockDirectoryProvider()
    private lazy var coordinator: CascadeCoordinator = {
        let provider = self.mockProvider
        return CascadeCoordinator(
            directoryProvider: provider,
            moveHandler: { [weak self] items, destination, completion in
                let moved = provider.mockMove(items: items, to: destination)
                DispatchQueue.main.async {
                    let relPath = destination.path.replacingOccurrences(of: "/mock/Desktop/", with: "")
                    let names = moved.map(\.lastPathComponent).joined(separator: ", ")
                    self?.statusLabel.stringValue = "移動完了: \(names)  →  \(relPath)"
                    self?.fileIcon.isHidden = true
                }
                completion(.success(moved))
            }
        )
    }()

    private let gradientLayer = CAGradientLayer()
    private let hintLabel = NSTextField(labelWithString: "「Invoice December.pdf」をドラッグして「Clients」フォルダ上でホバー → Juniper Studio → 2026 → Invoices へドロップ（Escでキャンセル）")
    private let statusLabel = NSTextField(labelWithString: "待機中（モック階層・実ファイル変更なし）")
    private let resetButton = NSButton(title: "リセット", target: nil, action: nil)

    private var fileIcon: MockDesktopIconView!
    private var folderIcons: [MockDesktopIconView] = []
    private var isDraggingMockFile = false
    private var dragGhostView: NSImageView?
    private var dragOffsetInFile: CGPoint = .zero

    override var acceptsFirstResponder: Bool { true }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setupDesktop()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        setupDesktop()
    }

    private func setupDesktop() {
        wantsLayer = true
        gradientLayer.colors = [
            NSColor(red: 0.11, green: 0.13, blue: 0.22, alpha: 1.0).cgColor,
            NSColor(red: 0.07, green: 0.08, blue: 0.13, alpha: 1.0).cgColor
        ]
        gradientLayer.startPoint = CGPoint(x: 0.2, y: 1.0)
        gradientLayer.endPoint = CGPoint(x: 0.8, y: 0.0)
        layer?.addSublayer(gradientLayer)

        hintLabel.font = NSFont.systemFont(ofSize: 12, weight: .regular)
        hintLabel.textColor = NSColor(white: 1.0, alpha: 0.72)
        hintLabel.lineBreakMode = .byWordWrapping
        hintLabel.maximumNumberOfLines = 2
        hintLabel.isEditable = false
        hintLabel.isBezeled = false
        hintLabel.drawsBackground = false
        addSubview(hintLabel)

        statusLabel.font = NSFont.monospacedSystemFont(ofSize: 11.5, weight: .medium)
        statusLabel.textColor = NSColor(red: 0.52, green: 0.78, blue: 1.0, alpha: 0.95)
        statusLabel.isEditable = false
        statusLabel.isBezeled = false
        statusLabel.drawsBackground = false
        addSubview(statusLabel)

        resetButton.bezelStyle = .rounded
        resetButton.target = self
        resetButton.action = #selector(resetSandbox)
        addSubview(resetButton)

        // Primary mock folder on the right (tests leftward cascade), plus Archive on left (tests rightward cascade)
        let clientsIcon = MockDesktopIconView(
            url: MockDirectoryProvider.rootClientsURL,
            isFolder: true,
            frame: NSRect(x: 0, y: 0, width: 92, height: 84)
        )
        let archiveIcon = MockDesktopIconView(
            url: MockDirectoryProvider.rootArchiveURL,
            isFolder: true,
            frame: NSRect(x: 0, y: 0, width: 92, height: 84)
        )
        folderIcons = [clientsIcon, archiveIcon]
        addSubview(clientsIcon)
        addSubview(archiveIcon)

        fileIcon = MockDesktopIconView(
            url: MockDirectoryProvider.mockFileURL,
            isFolder: false,
            frame: NSRect(x: 0, y: 0, width: 112, height: 84)
        )
        addSubview(fileIcon)
    }

    override func layout() {
        super.layout()
        gradientLayer.frame = bounds

        let w = bounds.width
        let h = bounds.height

        hintLabel.frame = NSRect(x: 20, y: h - 46, width: w - 130, height: 34)
        resetButton.frame = NSRect(x: w - 96, y: h - 40, width: 76, height: 26)
        statusLabel.frame = NSRect(x: 20, y: 16, width: w - 40, height: 18)

        // Right-side folder (Clients) + draggable file nearby
        if folderIcons.count >= 2 {
            folderIcons[0].frame = NSRect(x: w - 122, y: h - 180, width: 92, height: 84)
            folderIcons[1].frame = NSRect(x: 34, y: h - 180, width: 92, height: 84)
        }
        fileIcon.frame = NSRect(x: w - 132, y: h - 300, width: 112, height: 84)
    }

    @objc private func resetSandbox() {
        coordinator.cancelSession()
        mockProvider.resetTree()
        fileIcon.isHidden = false
        for folder in folderIcons {
            folder.setHighlighted(false)
        }
        statusLabel.stringValue = "リセット完了 — Invoice December.pdf を Clients へドラッグしてください"
    }

    // MARK: - Mouse Drag Simulation

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        let local = convert(event.locationInWindow, from: nil)
        guard !fileIcon.isHidden, fileIcon.frame.contains(local) else { return }

        isDraggingMockFile = true
        dragOffsetInFile = CGPoint(x: local.x - fileIcon.frame.minX, y: local.y - fileIcon.frame.minY)
        fileIcon.alphaValue = 0.45

        let ghost = NSImageView(frame: NSRect(x: local.x - 24, y: local.y - 24, width: 48, height: 48))
        ghost.image = NSWorkspace.shared.icon(for: .pdf)
        ghost.alphaValue = 0.85
        addSubview(ghost)
        dragGhostView = ghost

        let screenPt = NSEvent.mouseLocation
        coordinator.beginDragSession(draggedURLs: [fileIcon.itemURL], cursorLocation: screenPt)
        statusLabel.stringValue = "ドラッグ中: Invoice December.pdf"
    }

    override func mouseDragged(with event: NSEvent) {
        guard isDraggingMockFile else { return }
        let local = convert(event.locationInWindow, from: nil)
        dragGhostView?.frame.origin = CGPoint(x: local.x - 24, y: local.y - 24)

        let screenPt = NSEvent.mouseLocation
        let hoveredRoot = hitRootFolder(atLocalPoint: local)
        coordinator.updateHover(at: screenPt, externalRootTarget: hoveredRoot)
    }

    override func mouseUp(with event: NSEvent) {
        guard isDraggingMockFile else { return }
        finishDrag(cancelled: false)
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53, isDraggingMockFile {
            finishDrag(cancelled: true)
            return
        }
        super.keyDown(with: event)
    }

    private func finishDrag(cancelled: Bool) {
        isDraggingMockFile = false
        fileIcon.alphaValue = 1.0
        dragGhostView?.removeFromSuperview()
        dragGhostView = nil
        for folder in folderIcons {
            folder.setHighlighted(false)
        }

        if cancelled {
            coordinator.cancelSession()
            statusLabel.stringValue = "キャンセルしました (Esc)"
        } else {
            let dropped = coordinator.completeDrop(at: NSEvent.mouseLocation)
            if !dropped {
                statusLabel.stringValue = "パネル外ドロップのためキャンセルしました"
            }
        }
    }

    private func hitRootFolder(atLocalPoint local: CGPoint) -> RootFolderTarget? {
        guard let window else { return nil }
        var matched: RootFolderTarget?
        for folder in folderIcons {
            let hit = folder.frame.contains(local)
            folder.setHighlighted(hit)
            if hit {
                let rectInWindow = folder.convert(folder.bounds, to: nil)
                let rectInScreen = window.convertToScreen(rectInWindow)
                matched = RootFolderTarget(url: folder.itemURL, screenRect: rectInScreen)
            }
        }
        return matched
    }
}

@MainActor
public final class SandboxWindowController: NSWindowController {
    public init() {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 920, height: 560),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "CascadeDrop Sandbox (DEBUG)"
        window.appearance = NSAppearance(named: .darkAqua)
        window.isReleasedWhenClosed = false
        window.contentView = SandboxDesktopView(frame: NSRect(x: 0, y: 0, width: 920, height: 560))
        window.center()
        super.init(window: window)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    public func showSandbox() {
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}
#endif
