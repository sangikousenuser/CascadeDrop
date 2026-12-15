import AppKit
import QuartzCore

@MainActor
public protocol CascadePanelDropDelegate: AnyObject {
    func cascadePanel(_ panel: CascadePanel, didReceiveSystemDragUpdateAt screenPoint: CGPoint)
    func cascadePanel(_ panel: CascadePanel, didReceiveSystemDropWithURLs urls: [URL], at screenPoint: CGPoint) -> Bool
}

@MainActor
private final class CascadePanelDragHostView: NSView {
    override var isFlipped: Bool { true }
    weak var panel: CascadePanel?

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        notifyUpdate()
        return .move
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        notifyUpdate()
        return .move
    }

    override func wantsPeriodicDraggingUpdates() -> Bool {
        // Strict event-driven design: no periodic dragging timers.
        false
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        guard let panel else { return false }
        let urls = (sender.draggingPasteboard.readObjects(
            forClasses: [NSURL.self],
            options: [.urlReadingFileURLsOnly: true]
        ) as? [URL]) ?? []
        return panel.dropDelegate?.cascadePanel(
            panel,
            didReceiveSystemDropWithURLs: urls,
            at: NSEvent.mouseLocation
        ) ?? false
    }

    private func notifyUpdate() {
        guard let panel else { return }
        panel.dropDelegate?.cascadePanel(panel, didReceiveSystemDragUpdateAt: NSEvent.mouseLocation)
    }
}

@MainActor
public final class CascadePanel: NSPanel {
    public override var canBecomeKey: Bool { false }
    public override var canBecomeMain: Bool { false }

    public weak var dropDelegate: CascadePanelDropDelegate?

    public private(set) var depth: Int = 0
    public private(set) var directoryURL: URL?
    public private(set) var nodes: [FileNode] = []
    public private(set) var expandDirection: CascadeDirection = .right
    public private(set) var cardFrame: CGRect = .zero
    public private(set) var isDropSlotOpen: Bool = false

    private let hostView = CascadePanelDragHostView()
    private let cardView = FlippedView()
    private let visualEffectView = NSVisualEffectView()
    private let darkTintLayer = CALayer()
    private let borderLayer = CALayer()
    private let scrollView = NSScrollView()
    private let documentView = FlippedView()
    private let dropSlotView = DropSlotView()
    private let rowsContainerView = FlippedView()
    private let emptyLabel = NSTextField(labelWithString: "Empty Folder")

    private var rowPool: [CascadeRowView] = []
    private var activeRows: [CascadeRowView] = []
    private var baseCardHeight: CGFloat = 40
    private var maxAllowedHeight: CGFloat = 500
    private var currentAnimationToken: UInt64 = 0

    public init() {
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 220, height: 120),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: true
        )
        configureWindow()
        configureSubviews()
    }

    private func configureWindow() {
        isOpaque = false
        backgroundColor = .clear
        level = .popUpMenu
        hasShadow = true
        hidesOnDeactivate = false
        isFloatingPanel = true
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        animationBehavior = .none
        isReleasedWhenClosed = false
    }

    private func configureSubviews() {
        hostView.panel = self
        hostView.wantsLayer = true
        hostView.registerForDraggedTypes([.fileURL])
        contentView = hostView

        cardView.wantsLayer = true
        cardView.layer?.masksToBounds = false
        hostView.addSubview(cardView)

        visualEffectView.material = .hudWindow
        visualEffectView.blendingMode = .behindWindow
        visualEffectView.state = .active
        visualEffectView.appearance = NSAppearance(named: .darkAqua)
        visualEffectView.wantsLayer = true
        visualEffectView.layer?.cornerRadius = CascadeMetrics.panelCornerRadius
        visualEffectView.layer?.cornerCurve = .continuous
        visualEffectView.layer?.masksToBounds = true
        cardView.addSubview(visualEffectView)

        darkTintLayer.backgroundColor = CascadeMetrics.panelDarkTint.cgColor
        darkTintLayer.cornerRadius = CascadeMetrics.panelCornerRadius
        darkTintLayer.cornerCurve = .continuous
        visualEffectView.layer?.addSublayer(darkTintLayer)

        borderLayer.borderWidth = CascadeMetrics.panelBorderWidth
        borderLayer.borderColor = CascadeMetrics.panelSpecularBorder.cgColor
        borderLayer.cornerRadius = CascadeMetrics.panelCornerRadius
        borderLayer.cornerCurve = .continuous
        borderLayer.backgroundColor = NSColor.clear.cgColor
        visualEffectView.layer?.addSublayer(borderLayer)

        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.scrollerStyle = .overlay
        scrollView.documentView = documentView
        cardView.addSubview(scrollView)

        documentView.wantsLayer = true
        documentView.addSubview(dropSlotView)

        rowsContainerView.wantsLayer = true
        documentView.addSubview(rowsContainerView)

        emptyLabel.font = CascadeMetrics.emptyFont
        emptyLabel.textColor = NSColor(white: 1.0, alpha: 0.35)
        emptyLabel.alignment = .center
        emptyLabel.isEditable = false
        emptyLabel.isBezeled = false
        emptyLabel.drawsBackground = false
        emptyLabel.isHidden = true
        rowsContainerView.addSubview(emptyLabel)
    }

    // MARK: - Sizing & Configuration

    public static func preferredSize(for nodes: [FileNode], maxHeight: CGFloat) -> CGSize {
        let hasFiles = nodes.contains { !$0.isDirectory }
        let minW = hasFiles ? CascadeMetrics.filePanelMinWidth : CascadeMetrics.folderPanelMinWidth
        let maxW = hasFiles ? CascadeMetrics.filePanelMaxWidth : CascadeMetrics.folderPanelMaxWidth

        let titleAttrs: [NSAttributedString.Key: Any] = [.font: CascadeMetrics.titleFont]
        let dateAttrs: [NSAttributedString.Key: Any] = [.font: CascadeMetrics.dateFont]
        let pad = CascadeMetrics.panelInnerPadding
        let rowPad = CascadeMetrics.rowHorizontalPadding
        let gap = CascadeMetrics.rowElementGap

        var widest: CGFloat = minW
        for node in nodes {
            let nameW = (node.name as NSString).size(withAttributes: titleAttrs).width
            let trailingW: CGFloat
            if node.isDirectory {
                trailingW = 10 + gap
            } else {
                let dateStr = ShortDateFormatter.shared.string(from: node.modificationDate)
                let dw = dateStr.isEmpty ? 0 : ((dateStr as NSString).size(withAttributes: dateAttrs).width + gap + 2)
                trailingW = dw
            }
            let totalW = pad * 2 + rowPad * 2 + CascadeMetrics.iconSize + gap + ceil(nameW) + trailingW + 8
            if totalW > widest {
                widest = totalW
            }
            if widest >= maxW {
                widest = maxW
                break
            }
        }
        let width = min(max(widest, minW), maxW)

        let rowCount = max(nodes.count, 1)
        let contentHeight = CGFloat(rowCount) * CascadeMetrics.rowHeight
        let rawHeight = contentHeight + pad * 2
        let height = min(rawHeight, maxHeight)
        return CGSize(width: ceil(width), height: ceil(height))
    }

    public func configure(
        depth: Int,
        directoryURL: URL,
        nodes: [FileNode],
        cardFrame: CGRect,
        direction: CascadeDirection,
        maxAllowedHeight: CGFloat
    ) {
        currentAnimationToken &+= 1
        self.depth = depth
        self.directoryURL = directoryURL
        self.nodes = nodes
        self.expandDirection = direction
        self.cardFrame = cardFrame
        self.baseCardHeight = cardFrame.height
        self.maxAllowedHeight = maxAllowedHeight
        self.isDropSlotOpen = false

        dropSlotView.resetForReuse()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        rowsContainerView.layer?.removeAllAnimations()
        rowsContainerView.layer?.transform = CATransform3DIdentity
        cardView.layer?.removeAllAnimations()
        cardView.layer?.opacity = 1
        cardView.layer?.transform = CATransform3DIdentity
        CATransaction.commit()

        recycleActiveRows()
        activeRows.reserveCapacity(nodes.count)

        for node in nodes {
            let row = dequeueRow()
            row.configure(with: node, state: .normal)
            rowsContainerView.addSubview(row)
            activeRows.append(row)
        }
        emptyLabel.isHidden = !nodes.isEmpty

        applyWindowAndCardFrames(cardFrame)
        layoutContent(slotExpanded: false)
    }

    private func applyWindowAndCardFrames(_ targetCardFrame: CGRect) {
        self.cardFrame = targetCardFrame
        let bleed = CascadeMetrics.animationBleedInset
        let windowFrame = targetCardFrame.insetBy(dx: -bleed, dy: -bleed)
        setFrame(windowFrame, display: true)

        hostView.frame = NSRect(origin: .zero, size: windowFrame.size)
        cardView.frame = NSRect(
            x: bleed,
            y: bleed,
            width: targetCardFrame.width,
            height: targetCardFrame.height
        )
        visualEffectView.frame = cardView.bounds
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        darkTintLayer.frame = visualEffectView.bounds
        borderLayer.frame = visualEffectView.bounds
        CATransaction.commit()

        let pad = CascadeMetrics.panelInnerPadding
        scrollView.frame = cardView.bounds.insetBy(dx: pad, dy: pad)
    }

    private func layoutContent(slotExpanded: Bool) {
        let innerWidth = scrollView.bounds.width
        let rowH = CascadeMetrics.rowHeight
        let slotExtra: CGFloat = slotExpanded ? rowH : 0
        let listCount = max(activeRows.count, 1)
        let rowsHeight = CGFloat(listCount) * rowH
        let totalDocHeight = rowsHeight + slotExtra

        documentView.frame = NSRect(x: 0, y: 0, width: innerWidth, height: max(totalDocHeight, scrollView.bounds.height))
        dropSlotView.frame = NSRect(x: 0, y: 0, width: innerWidth, height: rowH)
        rowsContainerView.frame = NSRect(x: 0, y: 0, width: innerWidth, height: rowsHeight)

        for (idx, row) in activeRows.enumerated() {
            row.frame = NSRect(x: 0, y: CGFloat(idx) * rowH, width: innerWidth, height: rowH)
        }
        if !emptyLabel.isHidden {
            emptyLabel.frame = NSRect(x: 0, y: floor((rowH - 16) * 0.5), width: innerWidth, height: 16)
        }
    }

    // MARK: - Appearance & Dismissal Animations (GPU Composited)

    public func presentAnimated(from direction: CascadeDirection) {
        currentAnimationToken &+= 1
        orderFrontRegardless()
        layoutIfNeeded()

        guard let layer = cardView.layer else { return }
        ensureCenteredAnchorPoint(on: layer)

        // Offset starts toward the parent side (+/-10pt)
        let startOffsetX: CGFloat = (direction == .right)
            ? -CascadeMetrics.appearOffset
            : CascadeMetrics.appearOffset

        let startTransform = CATransform3DConcat(
            CATransform3DMakeScale(CascadeMetrics.appearScale, CascadeMetrics.appearScale, 1.0),
            CATransform3DMakeTranslation(startOffsetX, 0, 0)
        )

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.removeAllAnimations()
        layer.opacity = 1.0
        layer.transform = CATransform3DIdentity
        CATransaction.commit()

        let springTransform = CASpringAnimation(keyPath: "transform")
        springTransform.fromValue = NSValue(caTransform3D: startTransform)
        springTransform.toValue = NSValue(caTransform3D: CATransform3DIdentity)
        springTransform.mass = CascadeMetrics.appearMass
        springTransform.stiffness = CascadeMetrics.appearStiffness
        springTransform.damping = CascadeMetrics.appearDamping
        springTransform.duration = springTransform.settlingDuration

        let opacityAnim = CABasicAnimation(keyPath: "opacity")
        opacityAnim.fromValue = 0.0
        opacityAnim.toValue = 1.0
        opacityAnim.duration = 0.16
        opacityAnim.timingFunction = CAMediaTimingFunction(name: .easeOut)

        layer.add(springTransform, forKey: "panelAppearTransform")
        layer.add(opacityAnim, forKey: "panelAppearOpacity")
    }

    public func dismissAnimated(completion: @escaping @MainActor () -> Void) {
        currentAnimationToken &+= 1
        let token = currentAnimationToken

        guard let layer = cardView.layer else {
            resetAndOrderOut()
            completion()
            return
        }
        ensureCenteredAnchorPoint(on: layer)

        // Slide 6pt toward parent/origin direction
        let slideX: CGFloat = (expandDirection == .right)
            ? -CascadeMetrics.dismissSlideOffset
            : CascadeMetrics.dismissSlideOffset

        let endTransform = CATransform3DConcat(
            CATransform3DMakeScale(CascadeMetrics.dismissScale, CascadeMetrics.dismissScale, 1.0),
            CATransform3DMakeTranslation(slideX, 0, 0)
        )

        CATransaction.begin()
        CATransaction.setAnimationDuration(CascadeMetrics.dismissDuration)
        CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(name: .easeIn))
        CATransaction.setCompletionBlock { [weak self] in
            Task { @MainActor in
                guard let self, self.currentAnimationToken == token else { return }
                self.resetAndOrderOut()
                completion()
            }
        }

        let transformAnim = CABasicAnimation(keyPath: "transform")
        transformAnim.fromValue = NSValue(caTransform3D: layer.presentation()?.transform ?? layer.transform)
        transformAnim.toValue = NSValue(caTransform3D: endTransform)
        transformAnim.duration = CascadeMetrics.dismissDuration
        transformAnim.timingFunction = CAMediaTimingFunction(name: .easeIn)

        let opacityAnim = CABasicAnimation(keyPath: "opacity")
        opacityAnim.fromValue = layer.presentation()?.opacity ?? layer.opacity
        opacityAnim.toValue = 0.0
        opacityAnim.duration = CascadeMetrics.dismissDuration
        opacityAnim.timingFunction = CAMediaTimingFunction(name: .easeIn)

        layer.transform = endTransform
        layer.opacity = 0.0
        layer.add(transformAnim, forKey: "panelDismissTransform")
        layer.add(opacityAnim, forKey: "panelDismissOpacity")
        CATransaction.commit()
    }

    public func resetAndOrderOut() {
        currentAnimationToken &+= 1
        orderOut(nil)
        directoryURL = nil
        nodes = []
        isDropSlotOpen = false
        dropSlotView.resetForReuse()
        recycleActiveRows()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        cardView.layer?.removeAllAnimations()
        cardView.layer?.opacity = 1
        cardView.layer?.transform = CATransform3DIdentity
        rowsContainerView.layer?.removeAllAnimations()
        rowsContainerView.layer?.transform = CATransform3DIdentity
        CATransaction.commit()
    }

    // MARK: - Row States & Hit Testing

    public func setRowState(_ state: CascadeRowVisualState, at index: Int, animated: Bool = true) {
        guard index >= 0 && index < activeRows.count else { return }
        activeRows[index].setVisualState(state, animated: animated)
    }

    public func clearAllRowHighlights(animated: Bool = true) {
        for row in activeRows {
            row.setVisualState(.normal, animated: animated)
        }
    }

    /// Returns row index under `screenPoint`, or `nil` if outside rows (e.g., over drop slot or outside panel).
    public func rowIndex(at screenPoint: CGPoint) -> Int? {
        guard cardFrame.contains(screenPoint) else { return nil }
        let windowPoint = convertPoint(fromScreen: screenPoint)
        let docPoint = documentView.convert(windowPoint, from: nil)

        let yOffset: CGFloat = isDropSlotOpen ? CascadeMetrics.rowHeight : 0
        let adjustedY = docPoint.y - yOffset
        guard adjustedY >= 0 else { return nil }

        let idx = Int(floor(adjustedY / CascadeMetrics.rowHeight))
        guard idx >= 0 && idx < activeRows.count else { return nil }
        return idx
    }

    public func isPointInDropSlotArea(_ screenPoint: CGPoint) -> Bool {
        guard isDropSlotOpen, cardFrame.contains(screenPoint) else { return false }
        let windowPoint = convertPoint(fromScreen: screenPoint)
        let docPoint = documentView.convert(windowPoint, from: nil)
        return docPoint.y >= 0 && docPoint.y <= CascadeMetrics.rowHeight
    }

    public func rowFrameInScreen(at index: Int) -> CGRect? {
        guard index >= 0 && index < activeRows.count else { return nil }
        let row = activeRows[index]
        var rectInDoc = row.frame
        if isDropSlotOpen {
            rectInDoc.origin.y += CascadeMetrics.rowHeight
        }
        let rectInWindow = documentView.convert(rectInDoc, to: nil)
        return convertToScreen(rectInWindow)
    }

    // MARK: - Drop Slot Open / Close & Confirmation

    public func setDropSlotOpen(_ open: Bool, animated: Bool = true) {
        guard isDropSlotOpen != open else { return }
        isDropSlotOpen = open

        let rowH = CascadeMetrics.rowHeight
        let targetTranslationY: CGFloat = open ? rowH : 0

        // Expand panel downward (keeping maxY fixed) when slot opens if we're below maxAllowedHeight.
        let targetHeight: CGFloat = open
            ? min(baseCardHeight + rowH, maxAllowedHeight)
            : baseCardHeight
        var nextCardFrame = cardFrame
        let deltaH = targetHeight - nextCardFrame.height
        if abs(deltaH) > 0.5 {
            nextCardFrame.origin.y -= deltaH
            nextCardFrame.size.height = targetHeight
            if let screenVisible = screen?.visibleFrame ?? NSScreen.main?.visibleFrame {
                if nextCardFrame.minY < screenVisible.minY {
                    nextCardFrame.origin.y = screenVisible.minY
                }
            }
            applyWindowAndCardFrames(nextCardFrame)
        }
        layoutContent(slotExpanded: open)

        if open {
            dropSlotView.setReady(animated: animated)
        } else {
            dropSlotView.setHidden(animated: animated)
        }

        guard let rowsLayer = rowsContainerView.layer else { return }
        let targetTransform = CATransform3DMakeTranslation(0, targetTranslationY, 0)

        if animated {
            let currentY = rowsLayer.presentation()?.transform.m42 ?? rowsLayer.transform.m42
            let spring = CASpringAnimation(keyPath: "transform.translation.y")
            spring.fromValue = currentY
            spring.toValue = targetTranslationY
            spring.mass = CascadeMetrics.slotSpringMass
            spring.stiffness = CascadeMetrics.slotSpringStiffness
            spring.damping = CascadeMetrics.slotSpringDamping
            spring.duration = spring.settlingDuration

            CATransaction.begin()
            CATransaction.setDisableActions(true)
            rowsLayer.transform = targetTransform
            CATransaction.commit()
            rowsLayer.add(spring, forKey: "dropSlotShiftY")
        } else {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            rowsLayer.removeAllAnimations()
            rowsLayer.transform = targetTransform
            CATransaction.commit()
        }
    }

    public func dropSlotIconFrameInScreen() -> CGRect? {
        dropSlotView.iconFrameInScreen()
    }

    public func showDropConfirmation(icon: NSImage, title: String) {
        if !isDropSlotOpen {
            setDropSlotOpen(true, animated: false)
        }
        dropSlotView.showConfirmation(icon: icon, title: title, animated: true)
    }

    public func settleDropConfirmation() {
        dropSlotView.transitionToSettledRow(animated: true)
    }

    // MARK: - Helpers

    private func dequeueRow() -> CascadeRowView {
        if let reused = rowPool.popLast() {
            return reused
        }
        return CascadeRowView(frame: .zero)
    }

    private func recycleActiveRows() {
        for row in activeRows {
            row.removeFromSuperview()
            row.prepareForReuse()
            rowPool.append(row)
        }
        activeRows.removeAll(keepingCapacity: true)
    }

    private func ensureCenteredAnchorPoint(on layer: CALayer) {
        guard layer.anchorPoint != CGPoint(x: 0.5, y: 0.5) else { return }
        let frame = layer.frame
        layer.anchorPoint = CGPoint(x: 0.5, y: 0.5)
        layer.position = CGPoint(x: frame.midX, y: frame.midY)
    }
}
