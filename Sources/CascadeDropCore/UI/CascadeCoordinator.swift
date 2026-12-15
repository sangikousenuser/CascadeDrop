import AppKit

public struct RootFolderTarget: Equatable, Sendable {
    public let url: URL
    public let screenRect: CGRect

    public init(url: URL, screenRect: CGRect) {
        self.url = url
        self.screenRect = screenRect
    }
}

@MainActor
public final class CascadeCoordinator: CascadePanelDropDelegate {
    public typealias FileMoveHandler = @Sendable (
        _ items: [URL],
        _ destinationDirectory: URL,
        _ completion: @escaping @Sendable (Result<[URL], Error>) -> Void
    ) -> Void

    private let directoryProvider: DirectoryListingProvider
    private let moveHandler: FileMoveHandler
    private var panelPool: [CascadePanel] = []
    private var openPanels: [CascadePanel] = []
    private let dragBadge = FloatingDragBadge()

    // Active drag state
    public private(set) var isSessionActive: Bool = false
    private var draggedURLs: [URL] = []
    private var isCompletingDrop: Bool = false
    private var sessionToken: UInt64 = 0

    // Hover & spring-loading state
    private var pendingRootTarget: RootFolderTarget?
    private var openedRootURL: URL?
    private var rootHoverWorkItem: DispatchWorkItem?

    private var hoveredPanelDepth: Int?
    private var hoveredRowIndex: Int?
    private var subfolderHoverWorkItem: DispatchWorkItem?
    private var childCloseGraceWorkItem: DispatchWorkItem?

    // Safe Triangle tracking
    private var lastCursorPoint: CGPoint?
    private var safeTriangleFallbackWorkItem: DispatchWorkItem?

    // Dismiss scheduling
    private var dismissWorkItems: [DispatchWorkItem] = []

    /// Optional callback invoked when a session ends (after drop or cancel).
    public var onSessionEnded: (() -> Void)?

    /// Optional callback invoked on the main actor after files are successfully moved,
    /// providing `(originalURL, movedURL)` pairs for `⌘Z` undo tracking.
    public var onItemsMoved: (([MovedItemPair]) -> Void)?

    public init(
        directoryProvider: DirectoryListingProvider = FileSystemDirectoryProvider.shared,
        moveHandler: @escaping FileMoveHandler = { items, destination, completion in
            SafeFileMover.moveItems(items, to: destination, completion: completion)
        }
    ) {
        self.directoryProvider = directoryProvider
        self.moveHandler = moveHandler
        preallocatePanelPool()
    }

    private func preallocatePanelPool() {
        panelPool.reserveCapacity(CascadeMetrics.maxPooledPanels)
        for _ in 0..<CascadeMetrics.maxPooledPanels {
            let panel = CascadePanel()
            panel.dropDelegate = self
            panelPool.append(panel)
        }
    }

    // MARK: - Session Lifecycle

    public func beginDragSession(draggedURLs: [URL], cursorLocation: CGPoint) {
        guard !draggedURLs.isEmpty else { return }
        cancelPendingDismissals()
        resetInternalState(hidePanelsImmediately: true)

        sessionToken &+= 1
        self.isSessionActive = true
        self.isCompletingDrop = false
        self.draggedURLs = draggedURLs
        self.lastCursorPoint = cursorLocation

        if let firstURL = draggedURLs.first {
            let badgeIcon = IconCache.shared.badgeIcon(for: firstURL)
            dragBadge.configure(icon: badgeIcon, itemCount: draggedURLs.count)
        }
    }

    public func updateHover(at cursorLocation: CGPoint, externalRootTarget: RootFolderTarget?) {
        guard isSessionActive, !isCompletingDrop else { return }

        let previousCursor = lastCursorPoint
        lastCursorPoint = cursorLocation

        // 1. Check if cursor is inside any open cascade panel (check deepest -> shallowest)
        if let hitPanel = openPanels.reversed().first(where: { $0.cardFrame.contains(cursorLocation) }) {
            cancelRootHoverTimer()
            dragBadge.updatePosition(cursorScreenPoint: cursorLocation, visible: true)
            handleHoverInsidePanel(hitPanel, cursorLocation: cursorLocation, previousCursor: previousCursor)
            return
        }

        // 2. Cursor is outside all open panels
        dragBadge.updatePosition(cursorScreenPoint: cursorLocation, visible: false)
        cancelSubfolderHoverTimer()
        cancelChildCloseGraceTimer()
        cancelSafeTriangleFallback()
        hoveredPanelDepth = nil
        hoveredRowIndex = nil

        // Close drop slot on deepest panel if it was open
        if let deepest = openPanels.last, deepest.isDropSlotOpen {
            deepest.setDropSlotOpen(false, animated: true)
        }

        // 3. Check external root folder target (Desktop / Finder / Sandbox)
        if let target = externalRootTarget {
            // Avoid expanding a dragged folder into itself
            if draggedURLs.contains(where: { $0.standardizedFileURL == target.url.standardizedFileURL }) {
                cancelRootHoverTimer()
                return
            }

            if openedRootURL == target.url && !openPanels.isEmpty {
                return
            }

            if pendingRootTarget != target {
                pendingRootTarget = target
                scheduleRootExpansion(for: target)
            }
        } else {
            cancelRootHoverTimer()
            pendingRootTarget = nil
        }
    }

    /// Attempts to complete drop at `cursorLocation`. Returns `true` if dropped onto a valid cascade panel target.
    @discardableResult
    public func completeDrop(at cursorLocation: CGPoint) -> Bool {
        guard isSessionActive, !isCompletingDrop else { return false }

        // Find target panel under cursor
        guard let targetPanel = openPanels.reversed().first(where: { $0.cardFrame.contains(cursorLocation) }),
              let panelDirURL = targetPanel.directoryURL else {
            // Dropped outside panels -> cancel immediately
            cancelSession()
            return false
        }

        // Determine actual destination folder:
        // - If hovering a folder row in this panel AND no child panel is open for it, or if it's the active folder row:
        //   check whether user is over the drop slot / file area (drop into panelDirURL)
        //   or directly onto a highlighted folder row (drop into that folder).
        let destinationURL: URL
        let useDropSlotOnPanel: CascadePanel

        if targetPanel.isDropSlotOpen || targetPanel.isPointInDropSlotArea(cursorLocation) {
            destinationURL = panelDirURL
            useDropSlotOnPanel = targetPanel
        } else if let rowIdx = targetPanel.rowIndex(at: cursorLocation),
                  rowIdx < targetPanel.nodes.count,
                  targetPanel.nodes[rowIdx].isDirectory {
            let folderNode = targetPanel.nodes[rowIdx]
            // If child panel for this folder is already open, animate confirmation there if possible;
            // otherwise drop directly into the hovered folder.
            if targetPanel.depth + 1 < openPanels.count,
               openPanels[targetPanel.depth + 1].directoryURL == folderNode.url {
                destinationURL = folderNode.url
                useDropSlotOnPanel = openPanels[targetPanel.depth + 1]
            } else {
                destinationURL = folderNode.url
                useDropSlotOnPanel = targetPanel
            }
        } else {
            destinationURL = panelDirURL
            useDropSlotOnPanel = targetPanel
        }

        // Guard against dropping a folder into itself or a descendant
        for item in draggedURLs {
            if SafeFileMover.isSameOrDescendant(destination: destinationURL, of: item) {
                cancelSession()
                return false
            }
        }

        isCompletingDrop = true
        cancelRootHoverTimer()
        cancelSubfolderHoverTimer()
        cancelChildCloseGraceTimer()
        cancelSafeTriangleFallback()

        let itemsToMove = draggedURLs
        let token = sessionToken

        // Ensure drop slot is open on the target panel so we have exact landing coordinates
        if !useDropSlotOnPanel.isDropSlotOpen {
            useDropSlotOnPanel.setDropSlotOpen(true, animated: true)
        }

        let firstURL = itemsToMove[0]
        let confirmIcon = IconCache.shared.rowIcon(for: firstURL)
        let confirmTitle: String = itemsToMove.count == 1
            ? firstURL.lastPathComponent
            : "\(firstURL.lastPathComponent) (+\(itemsToMove.count - 1))"

        // 1. Begin background file move immediately and record undo pairs on success
        moveHandler(itemsToMove, destinationURL) { [weak self] result in
            if case .success(let movedURLs) = result {
                let pairs: [MovedItemPair] = zip(itemsToMove, movedURLs).compactMap { orig, moved in
                    let normOrig = orig.standardizedFileURL
                    let normMoved = moved.standardizedFileURL
                    guard normOrig != normMoved else { return nil }
                    return MovedItemPair(originalURL: normOrig, movedURL: normMoved)
                }
                if !pairs.isEmpty {
                    DispatchQueue.main.async {
                        self?.onItemsMoved?(pairs)
                    }
                }
            }
        }

        // 2. Suction flight (0.16s) -> confirmation crossfade (0.14s) -> hold (0.55s) -> reverse cascade dismiss
        let targetIconRect = useDropSlotOnPanel.dropSlotIconFrameInScreen()
            ?? CGRect(
                x: useDropSlotOnPanel.cardFrame.minX + 14,
                y: useDropSlotOnPanel.cardFrame.maxY - 28,
                width: 16,
                height: 16
            )

        dragBadge.animateSuction(from: cursorLocation, to: targetIconRect) { [weak self] in
            guard let self, self.sessionToken == token else { return }
            useDropSlotOnPanel.showDropConfirmation(icon: confirmIcon, title: confirmTitle)

            // Hold for 0.55s, then transition highlight to normal row and dismiss deepest -> root
            let holdItem = DispatchWorkItem { [weak self] in
                guard let self, self.sessionToken == token else { return }
                useDropSlotOnPanel.settleDropConfirmation()
                self.dismissPanelsReverseStaggered(token: token)
            }
            self.dismissWorkItems.append(holdItem)
            DispatchQueue.main.asyncAfter(deadline: .now() + CascadeMetrics.confirmHoldDuration, execute: holdItem)
        }

        return true
    }

    public func cancelSession() {
        guard isSessionActive || !openPanels.isEmpty else { return }
        sessionToken &+= 1
        let token = sessionToken
        isSessionActive = false
        isCompletingDrop = false
        draggedURLs = []
        cancelRootHoverTimer()
        cancelSubfolderHoverTimer()
        cancelChildCloseGraceTimer()
        cancelSafeTriangleFallback()
        dragBadge.hideImmediately()

        if openPanels.isEmpty {
            onSessionEnded?()
        } else {
            dismissPanelsReverseStaggered(token: token)
        }
    }

    // MARK: - CascadePanelDropDelegate (Real Finder Drag Bridge)

    public func cascadePanel(_ panel: CascadePanel, didReceiveSystemDragUpdateAt screenPoint: CGPoint) {
        updateHover(at: screenPoint, externalRootTarget: nil)
    }

    public func cascadePanel(
        _ panel: CascadePanel,
        didReceiveSystemDropWithURLs urls: [URL],
        at screenPoint: CGPoint
    ) -> Bool {
        if !isSessionActive && !urls.isEmpty {
            beginDragSession(draggedURLs: urls, cursorLocation: screenPoint)
        }
        return completeDrop(at: screenPoint)
    }

    // MARK: - Internal Panel Hover & Safe Triangle Logic

    private func handleHoverInsidePanel(
        _ panel: CascadePanel,
        cursorLocation: CGPoint,
        previousCursor: CGPoint?
    ) {
        let depth = panel.depth
        let isDeepestPanel = (depth == openPanels.count - 1)

        // Check Safe Triangle if a child panel exists to the side of this panel
        if depth + 1 < openPanels.count, let prev = previousCursor {
            let childPanel = openPanels[depth + 1]
            if SafeTriangle.shouldDeferHoverSwitch(
                previousPoint: prev,
                currentPoint: cursorLocation,
                childFrame: childPanel.cardFrame,
                direction: childPanel.expandDirection
            ) {
                scheduleSafeTriangleFallback(panel: panel, cursorLocation: cursorLocation)
                return
            }
        }
        cancelSafeTriangleFallback()

        let hitRow = panel.rowIndex(at: cursorLocation)

        // Determine whether this panel should open its Drop Target Slot.
        // CRITICAL anti-jitter rule:
        // Opening the Drop Slot shifts `rowsContainerView` down by 28pt. If hovering a folder row
        // closed the slot again, the rows would jump back up by 28pt right under the cursor, causing
        // an infinite oscillation loop between folder and file rows!
        // Therefore:
        // - Once the Drop Slot is open on the deepest panel, KEEP IT OPEN while the cursor stays
        //   inside this panel (it only closes when leaving the panel or when a child panel opens).
        // - On a non-deepest panel (which has an open child panel), keep the Drop Slot closed.
        let hoveringFolderRow: Bool = {
            guard let idx = hitRow, idx < panel.nodes.count else { return false }
            return panel.nodes[idx].isDirectory
        }()

        // Close drop slots on any OTHER panels (not the one currently under the cursor)
        for other in openPanels where other !== panel && other.isDropSlotOpen {
            other.setDropSlotOpen(false, animated: true)
        }

        if isDeepestPanel {
            if !panel.isDropSlotOpen {
                let hasNoSubfolders = !panel.nodes.contains(where: \.isDirectory)
                if hasNoSubfolders || !hoveringFolderRow {
                    panel.setDropSlotOpen(true, animated: true)
                }
            }
        }

        // Update row highlighting & spring-loading
        if hoveredPanelDepth == depth && hoveredRowIndex == hitRow {
            return
        }

        hoveredPanelDepth = depth
        hoveredRowIndex = hitRow
        cancelSubfolderHoverTimer()

        guard let rowIdx = hitRow, rowIdx < panel.nodes.count else {
            // Cursor is in drop slot or padding inside this panel
            if isDeepestPanel {
                cancelChildCloseGraceTimer()
                panel.clearAllRowHighlights(animated: true)
                updateAncestorAndTargetHighlights()
            } else {
                scheduleChildCloseGrace(fromDepth: depth + 1, openDropSlotOn: panel)
            }
            return
        }

        let node = panel.nodes[rowIdx]

        if node.isDirectory {
            let childMatchesHovered = (depth + 1 < openPanels.count && openPanels[depth + 1].directoryURL == node.url)

            if childMatchesHovered {
                cancelChildCloseGraceTimer()
            } else if depth + 1 < openPanels.count {
                // Moving to a sibling folder: give a short grace delay before closing the old child panel
                // so tiny wobbles across a row seam never flicker.
                scheduleChildCloseGrace(fromDepth: depth + 1, openDropSlotOn: nil)
            }

            // Highlight this hovered folder row as active accent blue, ancestors as translucent gray
            panel.clearAllRowHighlights(animated: true)
            panel.setRowState(.active, at: rowIdx, animated: true)
            markAncestorRows(upToDepth: depth - 1)

            // Spring-load subfolder if not already open and within pool capacity
            if !childMatchesHovered && depth + 1 < CascadeMetrics.maxPooledPanels {
                let isDraggedFolder = draggedURLs.contains { $0.standardizedFileURL == node.url.standardizedFileURL }
                if !isDraggedFolder {
                    scheduleSubfolderExpansion(parentPanel: panel, rowIndex: rowIdx, folderNode: node)
                }
            }
        } else {
            // Hovering a file row: if a deeper child panel is open, close it after a short grace delay
            // (prevents flickering when grazing the boundary between an expanded folder and a file).
            if depth + 1 < openPanels.count {
                scheduleChildCloseGrace(fromDepth: depth + 1, openDropSlotOn: panel)
            } else {
                cancelChildCloseGraceTimer()
                panel.clearAllRowHighlights(animated: true)
                updateAncestorAndTargetHighlights()
                if !panel.isDropSlotOpen {
                    panel.setDropSlotOpen(true, animated: true)
                }
            }
        }
    }

    private func scheduleChildCloseGrace(fromDepth startDepth: Int, openDropSlotOn panel: CascadePanel?) {
        cancelChildCloseGraceTimer()
        let token = sessionToken
        let item = DispatchWorkItem { [weak self] in
            guard let self, self.sessionToken == token, self.isSessionActive, !self.isCompletingDrop else { return }
            self.closePanels(fromDepth: startDepth)
            if let panel, self.openPanels.last === panel {
                panel.clearAllRowHighlights(animated: true)
                self.updateAncestorAndTargetHighlights()
                if !panel.isDropSlotOpen {
                    panel.setDropSlotOpen(true, animated: true)
                }
            }
        }
        childCloseGraceWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.14, execute: item)
    }

    private func cancelChildCloseGraceTimer() {
        childCloseGraceWorkItem?.cancel()
        childCloseGraceWorkItem = nil
    }

    private func scheduleSafeTriangleFallback(panel: CascadePanel, cursorLocation: CGPoint) {
        cancelSafeTriangleFallback()
        let token = sessionToken
        let item = DispatchWorkItem { [weak self] in
            guard let self, self.sessionToken == token, self.isSessionActive, !self.isCompletingDrop else { return }
            self.lastCursorPoint = nil
            self.handleHoverInsidePanel(panel, cursorLocation: cursorLocation, previousCursor: nil)
        }
        safeTriangleFallbackWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + CascadeMetrics.safeTriangleMaxDeferral, execute: item)
    }

    private func cancelSafeTriangleFallback() {
        safeTriangleFallbackWorkItem?.cancel()
        safeTriangleFallbackWorkItem = nil
    }

    // MARK: - Spring-Loading Expansion

    private func scheduleRootExpansion(for target: RootFolderTarget) {
        cancelRootHoverTimer()
        let token = sessionToken
        let item = DispatchWorkItem { [weak self] in
            guard let self, self.sessionToken == token, self.isSessionActive, !self.isCompletingDrop else { return }
            self.openRootPanel(for: target, token: token)
        }
        rootHoverWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + CascadeMetrics.rootHoverDelay, execute: item)
    }

    private func cancelRootHoverTimer() {
        rootHoverWorkItem?.cancel()
        rootHoverWorkItem = nil
    }

    private func scheduleSubfolderExpansion(parentPanel: CascadePanel, rowIndex: Int, folderNode: FileNode) {
        cancelSubfolderHoverTimer()
        let token = sessionToken
        let item = DispatchWorkItem { [weak self] in
            guard let self, self.sessionToken == token, self.isSessionActive, !self.isCompletingDrop else { return }
            self.openChildPanel(parentPanel: parentPanel, rowIndex: rowIndex, folderNode: folderNode, token: token)
        }
        subfolderHoverWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + CascadeMetrics.subfolderHoverDelay, execute: item)
    }

    private func cancelSubfolderHoverTimer() {
        subfolderHoverWorkItem?.cancel()
        subfolderHoverWorkItem = nil
    }

    private func openRootPanel(for target: RootFolderTarget, token: UInt64) {
        directoryProvider.loadContents(of: target.url) { [weak self] result in
            DispatchQueue.main.async {
                guard let self, self.sessionToken == token, self.isSessionActive, !self.isCompletingDrop else { return }
                let nodes = (try? result.get()) ?? []
                self.closePanels(fromDepth: 0)
                self.openedRootURL = target.url

                let screen = Self.screenContaining(point: CGPoint(x: target.screenRect.midX, y: target.screenRect.midY))
                let visibleFrame = screen.visibleFrame
                let maxH = floor(visibleFrame.height * CascadeMetrics.maxHeightScreenRatio)
                let size = CascadePanel.preferredSize(for: nodes, maxHeight: maxH)
                let placement = SmartPositioner.rootPlacement(
                    anchorRect: target.screenRect,
                    panelSize: size,
                    visibleFrame: visibleFrame
                )

                guard let panel = self.acquirePanel() else { return }
                panel.configure(
                    depth: 0,
                    directoryURL: target.url,
                    nodes: nodes,
                    cardFrame: placement.frame,
                    direction: placement.direction,
                    maxAllowedHeight: maxH
                )
                self.openPanels.append(panel)
                panel.presentAnimated(from: placement.direction)
            }
        }
    }

    private func openChildPanel(
        parentPanel: CascadePanel,
        rowIndex: Int,
        folderNode: FileNode,
        token: UInt64
    ) {
        let targetDepth = parentPanel.depth + 1
        guard targetDepth < CascadeMetrics.maxPooledPanels else { return }

        directoryProvider.loadContents(of: folderNode.url) { [weak self] result in
            DispatchQueue.main.async {
                guard let self, self.sessionToken == token, self.isSessionActive, !self.isCompletingDrop else { return }
                guard parentPanel.depth < self.openPanels.count,
                      self.openPanels[parentPanel.depth] === parentPanel else { return }

                let nodes = (try? result.get()) ?? []
                self.cancelChildCloseGraceTimer()
                self.closePanels(fromDepth: targetDepth)

                guard let updatedParentRowRect = parentPanel.rowFrameInScreen(at: rowIndex) else { return }

                let screen = Self.screenContaining(point: CGPoint(x: updatedParentRowRect.midX, y: updatedParentRowRect.midY))
                let visibleFrame = screen.visibleFrame
                let maxH = floor(visibleFrame.height * CascadeMetrics.maxHeightScreenRatio)
                let size = CascadePanel.preferredSize(for: nodes, maxHeight: maxH)
                let placement = SmartPositioner.childPlacement(
                    parentPanelFrame: parentPanel.cardFrame,
                    parentRowRect: updatedParentRowRect,
                    panelSize: size,
                    preferredDirection: parentPanel.expandDirection,
                    visibleFrame: visibleFrame
                )

                guard let childPanel = self.acquirePanel() else { return }
                childPanel.configure(
                    depth: targetDepth,
                    directoryURL: folderNode.url,
                    nodes: nodes,
                    cardFrame: placement.frame,
                    direction: placement.direction,
                    maxAllowedHeight: maxH
                )
                self.openPanels.append(childPanel)
                self.updateAncestorAndTargetHighlights()
                childPanel.presentAnimated(from: placement.direction)
            }
        }
    }

    // MARK: - Path Highlighting (§2.3 & §3.3)

    /// Upper ancestor rows keep translucent gray (`ancestorPath`),
    /// while the immediate parent row of the deepest open panel keeps macOS accent blue (`active`).
    private func updateAncestorAndTargetHighlights() {
        let count = openPanels.count
        guard count >= 2 else { return }

        for depth in 0..<(count - 1) {
            let panel = openPanels[depth]
            let childURL = openPanels[depth + 1].directoryURL
            let isImmediateParentOfDeepest = (depth == count - 2)
            let desiredState: CascadeRowVisualState = isImmediateParentOfDeepest ? .active : .ancestorPath

            for (idx, node) in panel.nodes.enumerated() {
                if node.url == childURL {
                    panel.setRowState(desiredState, at: idx, animated: true)
                } else {
                    panel.setRowState(.normal, at: idx, animated: true)
                }
            }
        }
    }

    private func markAncestorRows(upToDepth maxDepth: Int) {
        guard maxDepth >= 0 else { return }
        for depth in 0...maxDepth where depth + 1 < openPanels.count {
            let panel = openPanels[depth]
            let childURL = openPanels[depth + 1].directoryURL
            for (idx, node) in panel.nodes.enumerated() {
                panel.setRowState(node.url == childURL ? .ancestorPath : .normal, at: idx, animated: true)
            }
        }
    }

    // MARK: - Panel Pool & Reverse Staggered Dismissal (§5.5)

    private func acquirePanel() -> CascadePanel? {
        if let pooled = panelPool.popLast() {
            return pooled
        }
        guard openPanels.count < CascadeMetrics.maxPooledPanels else { return nil }
        let panel = CascadePanel()
        panel.dropDelegate = self
        return panel
    }

    private func closePanels(fromDepth startDepth: Int) {
        guard startDepth < openPanels.count else { return }
        let toClose = openPanels[startDepth...]
        openPanels.removeSubrange(startDepth...)
        for panel in toClose {
            panel.resetAndOrderOut()
            panelPool.append(panel)
        }
    }

    private func dismissPanelsReverseStaggered(token: UInt64) {
        let panelsToDismiss = openPanels
        openPanels.removeAll()
        openedRootURL = nil
        pendingRootTarget = nil
        hoveredPanelDepth = nil
        hoveredRowIndex = nil

        guard !panelsToDismiss.isEmpty else {
            finishSessionCleanup(token: token)
            return
        }

        let totalCount = panelsToDismiss.count
        var remaining = totalCount

        // Dismiss from deepest (depth = N - 1) back to root (depth = 0) with 65ms stagger
        for (orderIndex, panel) in panelsToDismiss.reversed().enumerated() {
            let delay = Double(orderIndex) * CascadeMetrics.dismissStaggerInterval
            let item = DispatchWorkItem { [weak self] in
                guard let self, self.sessionToken == token else { return }
                panel.dismissAnimated { [weak self] in
                    guard let self else { return }
                    self.panelPool.append(panel)
                    remaining -= 1
                    if remaining == 0 {
                        self.finishSessionCleanup(token: token)
                    }
                }
            }
            dismissWorkItems.append(item)
            if delay == 0 {
                item.perform()
            } else {
                DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
            }
        }
    }

    private func finishSessionCleanup(token: UInt64) {
        guard sessionToken == token else { return }
        isSessionActive = false
        isCompletingDrop = false
        draggedURLs = []
        lastCursorPoint = nil
        dragBadge.hideImmediately()
        onSessionEnded?()
    }

    private func cancelPendingDismissals() {
        for item in dismissWorkItems {
            item.cancel()
        }
        dismissWorkItems.removeAll()
    }

    private func resetInternalState(hidePanelsImmediately: Bool) {
        cancelRootHoverTimer()
        cancelSubfolderHoverTimer()
        cancelChildCloseGraceTimer()
        cancelSafeTriangleFallback()
        dragBadge.hideImmediately()
        pendingRootTarget = nil
        openedRootURL = nil
        hoveredPanelDepth = nil
        hoveredRowIndex = nil
        lastCursorPoint = nil
        if hidePanelsImmediately {
            closePanels(fromDepth: 0)
        }
    }

    private static func screenContaining(point: CGPoint) -> NSScreen {
        if let matched = NSScreen.screens.first(where: { $0.frame.contains(point) }) {
            return matched
        }
        return NSScreen.main ?? NSScreen.screens[0]
    }
}
