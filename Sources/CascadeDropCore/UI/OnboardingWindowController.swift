import AppKit
import QuartzCore

/// Resolves the `.app` bundle or Mach-O executable URL to drag into
/// macOS System Settings > Privacy & Security > Accessibility / Full Disk Access.
public enum AccessibilityTargetResolver {
    public static func targetURL(
        bundleURL: URL = Bundle.main.bundleURL,
        executableURL: URL? = Bundle.main.executableURL,
        commandLineArg0: String? = CommandLine.arguments.first
    ) -> URL {
        if bundleURL.pathExtension.lowercased() == "app" {
            return bundleURL.standardizedFileURL
        }
        if let executableURL {
            return executableURL.resolvingSymlinksInPath().standardizedFileURL
        }
        if let arg0 = commandLineArg0 {
            return URL(fileURLWithPath: arg0).resolvingSymlinksInPath().standardizedFileURL
        }
        return bundleURL.standardizedFileURL
    }
}

/// Returns the bundled `AppIcon.icns` when available, falling back to a programmatic CascadeDrop icon.
@MainActor
private func resolvedCascadeDropAppIcon(for targetURL: URL, size: CGFloat = 44) -> NSImage {
    if targetURL.pathExtension.lowercased() == "app" {
        let icnsURL = targetURL
            .appendingPathComponent("Contents/Resources/AppIcon.icns")
        if let loaded = NSImage(contentsOf: icnsURL) {
            let resized = NSImage(size: NSSize(width: size, height: size))
            resized.lockFocus()
            NSGraphicsContext.current?.imageInterpolation = .high
            loaded.draw(
                in: NSRect(x: 0, y: 0, width: size, height: size),
                from: .zero,
                operation: .sourceOver,
                fraction: 1.0
            )
            resized.unlockFocus()
            return resized
        }
    }

    if let bundledIcon = NSImage(named: NSImage.applicationIconName),
       Bundle.main.bundleURL.pathExtension.lowercased() == "app",
       Bundle.main.path(forResource: "AppIcon", ofType: "icns") != nil {
        let resized = NSImage(size: NSSize(width: size, height: size))
        resized.lockFocus()
        NSGraphicsContext.current?.imageInterpolation = .high
        bundledIcon.draw(
            in: NSRect(x: 0, y: 0, width: size, height: size),
            from: .zero,
            operation: .sourceOver,
            fraction: 1.0
        )
        resized.unlockFocus()
        return resized
    }

    let image = NSImage(size: NSSize(width: size, height: size))
    image.lockFocus()

    let rect = NSRect(x: 0, y: 0, width: size, height: size)
    let cornerRadius = size * 0.24
    let path = NSBezierPath(roundedRect: rect, xRadius: cornerRadius, yRadius: cornerRadius)

    let gradient = NSGradient(
        starting: NSColor(red: 0.16, green: 0.56, blue: 1.0, alpha: 1.0),
        ending: NSColor(red: 0.04, green: 0.38, blue: 0.92, alpha: 1.0)
    )
    gradient?.draw(in: path, angle: -90)

    let symConfig = NSImage.SymbolConfiguration(pointSize: size * 0.46, weight: .semibold)
    if let sym = NSImage(systemSymbolName: "square.stack.3d.down.right", accessibilityDescription: "CascadeDrop")?
        .withSymbolConfiguration(symConfig) {
        let tinted = NSImage(size: sym.size)
        tinted.lockFocus()
        NSColor.white.set()
        let symRect = NSRect(origin: .zero, size: sym.size)
        sym.draw(in: symRect, from: .zero, operation: .sourceOver, fraction: 1.0)
        symRect.fill(using: .sourceAtop)
        tinted.unlockFocus()

        let drawRect = NSRect(
            x: (size - sym.size.width) * 0.5,
            y: (size - sym.size.height) * 0.5,
            width: sym.size.width,
            height: sym.size.height
        )
        tinted.draw(in: drawRect)
    }

    image.unlockFocus()
    return image
}

public enum OnboardingArrowMode: Equatable, Sendable {
    /// Pill sits to the right of System Settings; arrow curves leftward from the pill's left edge.
    case pointLeft
    /// Pill sits to the left of System Settings; arrow curves rightward from the pill's right edge.
    case pointRight
    /// Pill sits above or in the top header of System Settings; arrow emerges from the left side and curves downward into the list.
    case sideCurveDown
    /// Pill sits cleanly below System Settings; arrow curves upward into the list.
    case pointUp
}

public struct OnboardingPlacementResult: Equatable, Sendable {
    public let windowFrame: CGRect
    public let pillFrameInWindow: CGRect
    public let arrowFrameInWindow: CGRect
    public let arrowMode: OnboardingArrowMode
}

/// Computes non-overlapping placement for the floating permission pill + directional arrow
/// relative to macOS System Settings.
public enum OnboardingPositioner {
    public static let pillWidth: CGFloat = 384
    public static let pillHeight: CGFloat = 64
    public static let outerMargin: CGFloat = 12
    public static let horizontalArrowWidth: CGFloat = 54
    public static let verticalArrowHeight: CGFloat = 44

    public static func placement(
        settingsRect: CGRect?,
        visibleFrame: CGRect
    ) -> OnboardingPlacementResult {
        guard let settings = settingsRect else {
            return makeBottomCenteredFallback(visibleFrame: visibleFrame)
        }

        let spaceRight = visibleFrame.maxX - settings.maxX
        let spaceLeft = settings.minX - visibleFrame.minX
        let spaceAbove = visibleFrame.maxY - settings.maxY
        let spaceBelow = settings.minY - visibleFrame.minY

        let sideTotalW = outerMargin * 2 + horizontalArrowWidth + pillWidth
        let sideTotalH = outerMargin * 2 + pillHeight

        // 1. Prefer placing cleanly to the RIGHT of System Settings (arrow points left from pill's left side)
        if spaceRight >= sideTotalW + 6 {
            let x = min(settings.maxX + 2, visibleFrame.maxX - sideTotalW - 4)
            let idealY = settings.maxY - 210
            let y = clampY(idealY, height: sideTotalH, in: visibleFrame)
            let pillFrame = CGRect(x: outerMargin + horizontalArrowWidth, y: outerMargin, width: pillWidth, height: pillHeight)
            let arrowFrame = CGRect(x: outerMargin, y: outerMargin + 8, width: horizontalArrowWidth + 2, height: pillHeight - 16)
            return OnboardingPlacementResult(
                windowFrame: CGRect(x: floor(x), y: floor(y), width: sideTotalW, height: sideTotalH),
                pillFrameInWindow: pillFrame,
                arrowFrameInWindow: arrowFrame,
                arrowMode: .pointLeft
            )
        }

        // 2. Or cleanly to the LEFT of System Settings (arrow points right from pill's right side)
        if spaceLeft >= sideTotalW + 6 {
            let x = max(visibleFrame.minX + 4, settings.minX - sideTotalW - 2)
            let idealY = settings.maxY - 210
            let y = clampY(idealY, height: sideTotalH, in: visibleFrame)
            let pillFrame = CGRect(x: outerMargin, y: outerMargin, width: pillWidth, height: pillHeight)
            let arrowFrame = CGRect(x: outerMargin + pillWidth - 2, y: outerMargin + 8, width: horizontalArrowWidth + 2, height: pillHeight - 16)
            return OnboardingPlacementResult(
                windowFrame: CGRect(x: floor(x), y: floor(y), width: sideTotalW, height: sideTotalH),
                pillFrameInWindow: pillFrame,
                arrowFrameInWindow: arrowFrame,
                arrowMode: .pointRight
            )
        }

        // 3. Cleanly BELOW System Settings if there is ample vertical room so the arrow never covers list rows
        let verticalTotalW = outerMargin * 2 + pillWidth
        let verticalTotalH = outerMargin * 2 + pillHeight + verticalArrowHeight
        if spaceBelow >= pillHeight + 36 {
            let idealX = settings.minX + settings.width * 0.65 - verticalTotalW * 0.5
            let x = clampX(idealX, width: verticalTotalW, in: visibleFrame)
            let y = max(visibleFrame.minY + 4, settings.minY - (outerMargin + pillHeight + 10))
            let pillFrame = CGRect(x: outerMargin, y: outerMargin, width: pillWidth, height: pillHeight)
            let arrowFrame = CGRect(x: outerMargin + 16, y: outerMargin + pillHeight, width: 44, height: verticalArrowHeight)
            return OnboardingPlacementResult(
                windowFrame: CGRect(x: floor(x), y: floor(y), width: verticalTotalW, height: verticalTotalH),
                pillFrameInWindow: pillFrame,
                arrowFrameInWindow: arrowFrame,
                arrowMode: .pointUp
            )
        }

        // 4. Otherwise place at the TOP (above Settings if space allows, or neatly in the top header area)
        //    with the blue arrow curving out horizontally from the LEFT side of the pill downward into the list!
        let topTotalW = outerMargin * 2 + horizontalArrowWidth + pillWidth
        let topTotalH = outerMargin * 2 + pillHeight + 34
        let idealX = settings.maxX - topTotalW - 14
        let x = clampX(idealX, width: topTotalW, in: visibleFrame)

        let idealY: CGFloat
        if spaceAbove >= pillHeight + 18 {
            // Float just above the top edge of System Settings
            idealY = settings.maxY - 30
        } else {
            // Sit cleanly over the top header bar of System Settings (well above the app list)
            idealY = settings.maxY - topTotalH - 4
        }
        let y = clampY(idealY, height: topTotalH, in: visibleFrame)

        let pillFrame = CGRect(
            x: outerMargin + horizontalArrowWidth,
            y: outerMargin + 34,
            width: pillWidth,
            height: pillHeight
        )
        let arrowFrame = CGRect(
            x: outerMargin,
            y: outerMargin,
            width: horizontalArrowWidth + 2,
            height: pillHeight + 18
        )
        return OnboardingPlacementResult(
            windowFrame: CGRect(x: floor(x), y: floor(y), width: topTotalW, height: topTotalH),
            pillFrameInWindow: pillFrame,
            arrowFrameInWindow: arrowFrame,
            arrowMode: .sideCurveDown
        )
    }

    private static func makeBottomCenteredFallback(visibleFrame: CGRect) -> OnboardingPlacementResult {
        let totalW = outerMargin * 2 + pillWidth
        let totalH = outerMargin * 2 + pillHeight + verticalArrowHeight
        let x = floor(visibleFrame.midX - totalW * 0.5)
        let y = floor(visibleFrame.minY + visibleFrame.height * 0.14)
        let pillFrame = CGRect(x: outerMargin, y: outerMargin, width: pillWidth, height: pillHeight)
        let arrowFrame = CGRect(x: outerMargin + 16, y: outerMargin + pillHeight, width: 44, height: verticalArrowHeight)
        return OnboardingPlacementResult(
            windowFrame: CGRect(x: x, y: y, width: totalW, height: totalH),
            pillFrameInWindow: pillFrame,
            arrowFrameInWindow: arrowFrame,
            arrowMode: .pointUp
        )
    }

    private static func clampX(_ x: CGFloat, width: CGFloat, in frame: CGRect) -> CGFloat {
        min(max(x, frame.minX + 8), frame.maxX - width - 8)
    }

    private static func clampY(_ y: CGFloat, height: CGFloat, in frame: CGRect) -> CGFloat {
        min(max(y, frame.minY + 8), frame.maxY - height - 8)
    }
}

/// Curly blue directional arrow that adapts its curve to the pill's placement around System Settings.
@MainActor
private final class CurlyArrowView: NSView {
    var mode: OnboardingArrowMode = .pointLeft {
        didSet { needsLayout = true }
    }

    private let shaftLayer = CAShapeLayer()
    private let headLayer = CAShapeLayer()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        setupLayers()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setupLayers() {
        let strokeColor = NSColor(red: 0.08, green: 0.52, blue: 1.0, alpha: 1.0).cgColor

        for shape in [shaftLayer, headLayer] {
            shape.fillColor = NSColor.clear.cgColor
            shape.strokeColor = strokeColor
            shape.lineWidth = 2.6
            shape.lineCap = .round
            shape.lineJoin = .round
            layer?.addSublayer(shape)
        }
    }

    override func layout() {
        super.layout()
        let w = bounds.width
        let h = bounds.height
        let shaft = CGMutablePath()
        let head = CGMutablePath()

        switch mode {
        case .pointLeft:
            // Emerges from right edge (pill's left side), loops gently, points LEFT
            let cy = h * 0.5
            shaft.move(to: CGPoint(x: w - 2, y: cy))
            shaft.addCurve(
                to: CGPoint(x: w * 0.54, y: cy + 9),
                control1: CGPoint(x: w * 0.76, y: cy - 6),
                control2: CGPoint(x: w * 0.72, y: cy + 12)
            )
            shaft.addCurve(
                to: CGPoint(x: w * 0.50, y: cy - 6),
                control1: CGPoint(x: w * 0.40, y: cy + 6),
                control2: CGPoint(x: w * 0.40, y: cy - 10)
            )
            shaft.addCurve(
                to: CGPoint(x: 6, y: cy + 2),
                control1: CGPoint(x: w * 0.62, y: cy - 2),
                control2: CGPoint(x: w * 0.28, y: cy + 4)
            )
            let tip = CGPoint(x: 5, y: cy + 2)
            head.move(to: CGPoint(x: tip.x + 8, y: tip.y + 7))
            head.addLine(to: tip)
            head.addLine(to: CGPoint(x: tip.x + 8, y: tip.y - 7))

        case .pointRight:
            // Emerges from left edge (pill's right side), loops gently, points RIGHT
            let cy = h * 0.5
            shaft.move(to: CGPoint(x: 2, y: cy))
            shaft.addCurve(
                to: CGPoint(x: w * 0.46, y: cy + 9),
                control1: CGPoint(x: w * 0.24, y: cy - 6),
                control2: CGPoint(x: w * 0.28, y: cy + 12)
            )
            shaft.addCurve(
                to: CGPoint(x: w * 0.50, y: cy - 6),
                control1: CGPoint(x: w * 0.60, y: cy + 6),
                control2: CGPoint(x: w * 0.60, y: cy - 10)
            )
            shaft.addCurve(
                to: CGPoint(x: w - 6, y: cy + 2),
                control1: CGPoint(x: w * 0.38, y: cy - 2),
                control2: CGPoint(x: w * 0.72, y: cy + 4)
            )
            let tip = CGPoint(x: w - 5, y: cy + 2)
            head.move(to: CGPoint(x: tip.x - 8, y: tip.y + 7))
            head.addLine(to: tip)
            head.addLine(to: CGPoint(x: tip.x - 8, y: tip.y - 7))

        case .sideCurveDown:
            // Emerges horizontally from right-upper side (left edge of pill) and curves gracefully DOWN toward the list
            let startY = h - 22
            shaft.move(to: CGPoint(x: w - 2, y: startY))
            shaft.addCurve(
                to: CGPoint(x: w * 0.42, y: startY + 2),
                control1: CGPoint(x: w * 0.72, y: startY + 8),
                control2: CGPoint(x: w * 0.54, y: startY + 10)
            )
            shaft.addCurve(
                to: CGPoint(x: 16, y: 7),
                control1: CGPoint(x: 22, y: startY - 6),
                control2: CGPoint(x: 14, y: h * 0.36)
            )
            let tip = CGPoint(x: 16, y: 6)
            head.move(to: CGPoint(x: tip.x - 7, y: tip.y + 8))
            head.addLine(to: tip)
            head.addLine(to: CGPoint(x: tip.x + 7, y: tip.y + 7))

        case .pointUp:
            let cx = w * 0.5
            shaft.move(to: CGPoint(x: cx - 2, y: 2))
            shaft.addCurve(
                to: CGPoint(x: cx + 9, y: h * 0.44),
                control1: CGPoint(x: cx - 9, y: h * 0.28),
                control2: CGPoint(x: cx + 11, y: h * 0.24)
            )
            shaft.addCurve(
                to: CGPoint(x: cx - 5, y: h * 0.48),
                control1: CGPoint(x: cx + 7, y: h * 0.62),
                control2: CGPoint(x: cx - 9, y: h * 0.60)
            )
            shaft.addCurve(
                to: CGPoint(x: cx - 1, y: h - 6),
                control1: CGPoint(x: cx - 3, y: h * 0.34),
                control2: CGPoint(x: cx + 2, y: h * 0.72)
            )
            let tip = CGPoint(x: cx - 1, y: h - 4)
            head.move(to: CGPoint(x: tip.x - 7, y: tip.y - 8))
            head.addLine(to: tip)
            head.addLine(to: CGPoint(x: tip.x + 7, y: tip.y - 7))
        }

        shaftLayer.path = shaft
        headLayer.path = head
    }
}

public enum OnboardingPermissionStep: Equatable, Sendable {
    case accessibility
    case fullDiskAccess

    public var settingsURLString: String {
        switch self {
        case .accessibility:
            return "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"
        case .fullDiskAccess:
            return "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles"
        }
    }

    public func promptText(showStepNumbers: Bool) -> String {
        switch self {
        case .accessibility:
            return L10n.string(showStepNumbers ? "onboarding.accessibility.step" : "onboarding.accessibility")
        case .fullDiskAccess:
            return L10n.string(showStepNumbers ? "onboarding.fullDiskAccess.step" : "onboarding.fullDiskAccess")
        }
    }
}

/// Interactive Liquid Glass / translucent pill that initiates a native file drag (`NSDraggingSource`)
/// when dragged from the app icon or pill body.
@MainActor
private final class DragPermissionPillView: NSView, NSDraggingSource {
    let targetURL: URL
    var onCloseClicked: (() -> Void)?
    var onDragEnded: (() -> Void)?
    var onRelaunchClicked: (() -> Void)?

    private let glassSurface = LiquidGlassSurfaceView(
        cornerRadius: 22,
        tintColor: NSColor(white: 0.10, alpha: 0.64),
        style: .regular,
        flipped: false
    )
    private let iconView = NSImageView()
    private let label = NSTextField(labelWithString: L10n.string("onboarding.accessibility"))
    private let relaunchButton = NSButton(title: L10n.string("onboarding.relaunch"), target: nil, action: nil)
    private let closeButton = NSButton()
    private let appIconImage: NSImage

    private var mouseDownEvent: NSEvent?
    private var mouseDownPoint: CGPoint?
    private var didStartDrag = false

    override var mouseDownCanMoveWindow: Bool { false }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        let local = convert(point, from: superview)
        guard bounds.contains(local) else { return nil }
        let inContent = glassSurface.contentContainer.convert(local, from: self)
        if !closeButton.isHidden, closeButton.frame.contains(inContent) {
            return closeButton
        }
        if !relaunchButton.isHidden, relaunchButton.frame.contains(inContent) {
            return relaunchButton
        }
        return self
    }

    init(targetURL: URL) {
        self.targetURL = targetURL
        self.appIconImage = resolvedCascadeDropAppIcon(for: targetURL, size: 44)
        super.init(frame: .zero)
        setupView()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setupView() {
        wantsLayer = true
        layer?.cornerRadius = 22
        layer?.cornerCurve = .continuous
        layer?.masksToBounds = false
        layer?.shadowColor = NSColor.black.cgColor
        layer?.shadowOpacity = 0.28
        layer?.shadowRadius = 16
        layer?.shadowOffset = CGSize(width: 0, height: -6)

        addSubview(glassSurface)
        let content = glassSurface.contentContainer

        iconView.image = appIconImage
        iconView.imageScaling = .scaleProportionallyUpOrDown
        iconView.wantsLayer = true
        iconView.layer?.shadowColor = NSColor.black.cgColor
        iconView.layer?.shadowOpacity = 0.25
        iconView.layer?.shadowRadius = 4
        iconView.layer?.shadowOffset = CGSize(width: 0, height: -1)
        content.addSubview(iconView)

        label.font = NSFont.systemFont(ofSize: 13, weight: .medium)
        label.textColor = NSColor(white: 1.0, alpha: 0.94)
        label.lineBreakMode = .byWordWrapping
        label.maximumNumberOfLines = 2
        label.isEditable = false
        label.isBezeled = false
        label.drawsBackground = false
        content.addSubview(label)

        relaunchButton.bezelStyle = .inline
        relaunchButton.font = NSFont.systemFont(ofSize: 11.5, weight: .semibold)
        relaunchButton.contentTintColor = .white
        relaunchButton.isHidden = true
        relaunchButton.target = self
        relaunchButton.action = #selector(handleRelaunch)
        content.addSubview(relaunchButton)

        let closeCfg = NSImage.SymbolConfiguration(pointSize: 10, weight: .semibold)
        let closeImg = NSImage(systemSymbolName: "xmark", accessibilityDescription: "Close")?
            .withSymbolConfiguration(closeCfg)
        closeImg?.isTemplate = true
        closeButton.image = closeImg
        closeButton.isBordered = false
        closeButton.contentTintColor = NSColor(white: 1.0, alpha: 0.45)
        closeButton.target = self
        closeButton.action = #selector(handleClose)
        content.addSubview(closeButton)
    }

    override func layout() {
        super.layout()
        glassSurface.frame = bounds
        glassSurface.layoutSubtreeIfNeeded()

        let h = bounds.height
        let w = bounds.width

        iconView.frame = NSRect(x: 10, y: floor((h - 44) * 0.5), width: 44, height: 44)
        closeButton.frame = NSRect(x: w - 26, y: h - 24, width: 16, height: 16)

        let labelX: CGFloat = 66
        var rightEdge = w - 30
        if !relaunchButton.isHidden {
            let btnW: CGFloat = max(64, ceil(relaunchButton.attributedTitle.size().width) + 18)
            let btnH: CGFloat = 24
            relaunchButton.frame = NSRect(
                x: rightEdge - btnW,
                y: floor((h - btnH) * 0.5),
                width: btnW,
                height: btnH
            )
            rightEdge -= (btnW + 8)
        }
        let labelW = max(0, rightEdge - labelX)
        let labelSize = label.cell?.cellSize(forBounds: NSRect(x: 0, y: 0, width: labelW, height: 42)) ?? NSSize(width: labelW, height: 18)
        let labelH = min(38, max(18, ceil(labelSize.height)))
        label.frame = NSRect(x: labelX, y: floor((h - labelH) * 0.5), width: labelW, height: labelH)
    }

    override func resetCursorRects() {
        super.resetCursorRects()
        addCursorRect(bounds, cursor: .openHand)
    }

    override func mouseDown(with event: NSEvent) {
        let local = convert(event.locationInWindow, from: nil)
        let inContent = glassSurface.contentContainer.convert(local, from: self)
        if closeButton.frame.contains(inContent) || (!relaunchButton.isHidden && relaunchButton.frame.contains(inContent)) {
            return
        }
        mouseDownEvent = event
        mouseDownPoint = local
        didStartDrag = false
        NSCursor.closedHand.push()
    }

    override func mouseDragged(with event: NSEvent) {
        guard !didStartDrag else { return }
        let current = convert(event.locationInWindow, from: nil)
        if let start = mouseDownPoint, hypot(current.x - start.x, current.y - start.y) < 1.5 {
            return
        }

        didStartDrag = true
        NSCursor.pop()

        let fileURL = targetURL.standardizedFileURL
        let item = NSDraggingItem(pasteboardWriter: fileURL as NSURL)
        let dragSize = NSSize(width: 48, height: 48)
        let dragImg = resolvedCascadeDropAppIcon(for: targetURL, size: 48)
        let dragFrame = NSRect(
            x: current.x - dragSize.width * 0.5,
            y: current.y - dragSize.height * 0.5,
            width: dragSize.width,
            height: dragSize.height
        )
        item.setDraggingFrame(dragFrame, contents: dragImg)

        let dragTriggerEvent = mouseDownEvent ?? event
        let session = beginDraggingSession(with: [item], event: dragTriggerEvent, source: self)
        session.animatesToStartingPositionsOnCancelOrFail = true
    }

    override func mouseUp(with event: NSEvent) {
        if !didStartDrag {
            NSCursor.pop()
        }
        mouseDownEvent = nil
        mouseDownPoint = nil
        didStartDrag = false
    }

    func draggingSession(
        _ session: NSDraggingSession,
        sourceOperationMaskFor context: NSDraggingContext
    ) -> NSDragOperation {
        return [.copy, .link, .generic]
    }

    func draggingSession(
        _ session: NSDraggingSession,
        endedAt screenPoint: NSPoint,
        operation: NSDragOperation
    ) {
        mouseDownEvent = nil
        mouseDownPoint = nil
        didStartDrag = false
        onDragEnded?()
    }

    func configureForStep(_ step: OnboardingPermissionStep, showStepNumbers: Bool) {
        iconView.image = appIconImage
        iconView.contentTintColor = nil
        label.stringValue = step.promptText(showStepNumbers: showStepNumbers)
        relaunchButton.isHidden = true
        closeButton.isHidden = false
        needsLayout = true
    }

    func showQuitAndReopenHint(granted: Bool = false) {
        if granted {
            let cfg = NSImage.SymbolConfiguration(pointSize: 28, weight: .semibold)
            let img = NSImage(systemSymbolName: "checkmark.circle.fill", accessibilityDescription: "Granted")?
                .withSymbolConfiguration(cfg)
            img?.isTemplate = true
            iconView.image = img
            iconView.contentTintColor = NSColor.systemGreen
            label.stringValue = L10n.string("onboarding.quitAndReopenGranted")
        } else {
            label.stringValue = L10n.string("onboarding.quitAndReopen")
        }
        relaunchButton.isHidden = false
        needsLayout = true
    }

    func showGrantedState(message: String) {
        let cfg = NSImage.SymbolConfiguration(pointSize: 28, weight: .semibold)
        let img = NSImage(systemSymbolName: "checkmark.circle.fill", accessibilityDescription: "Granted")?
            .withSymbolConfiguration(cfg)
        img?.isTemplate = true
        iconView.image = img
        iconView.contentTintColor = NSColor.systemGreen
        label.stringValue = message
        relaunchButton.isHidden = true
        closeButton.isHidden = true
        needsLayout = true
    }

    @objc private func handleClose() {
        onCloseClicked?()
    }

    @objc private func handleRelaunch() {
        onRelaunchClicked?()
    }
}

@MainActor
private final class OnboardingPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

@MainActor
private final class OnboardingRootView: NSView {
    weak var pillView: NSView?

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard let pillView else { return nil }
        let local = convert(point, from: superview)
        guard pillView.frame.contains(local) else { return nil }
        return pillView.hitTest(local)
    }
}

/// Minimal floating drag-to-grant Accessibility & Full Disk Access prompt.
/// Automatically positions itself beside or above System Settings so the pill and arrow
/// never overlap list rows or +/- buttons.
/// Timers run ONLY while this panel is on screen (0.0% idle CPU once dismissed).
@MainActor
public final class OnboardingWindowController: NSWindowController {
    public var onPermissionGranted: (() -> Void)?
    public var onAllPermissionsCompleted: (() -> Void)?
    public var onClose: (() -> Void)?
    #if DEBUG
    public var onOpenSandbox: (() -> Void)?
    #endif

    private let targetURL: URL
    private let rootView = OnboardingRootView()
    private let arrowView = CurlyArrowView()
    private let pillView: DragPermissionPillView

    private var permissionCheckTimer: Timer?
    private var localKeyMonitor: Any?
    private var currentStep: OnboardingPermissionStep = .accessibility
    private var isTwoStepFlow = false
    private var isTransitioningStep = false

    public init(targetURL: URL = AccessibilityTargetResolver.targetURL()) {
        self.targetURL = targetURL
        self.pillView = DragPermissionPillView(targetURL: targetURL)

        let panel = OnboardingPanel(
            contentRect: NSRect(x: 0, y: 0, width: 460, height: 120),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.level = .floating
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.isMovable = false
        panel.isMovableByWindowBackground = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        panel.isReleasedWhenClosed = false

        super.init(window: panel)
        setupUI(in: panel)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setupUI(in panel: NSPanel) {
        rootView.wantsLayer = true
        rootView.pillView = pillView
        panel.contentView = rootView

        pillView.onCloseClicked = { [weak self] in
            self?.closeOnboarding()
        }
        pillView.onDragEnded = { [weak self] in
            self?.handleDragEnded()
        }
        pillView.onRelaunchClicked = {
            AppBundleBuilder.relaunchCurrentAppBundle()
        }
        rootView.addSubview(pillView)
        rootView.addSubview(arrowView)
    }

    public func showOnboarding(startingAt requestedStep: OnboardingPermissionStep? = nil) {
        let hasAX = FinderAXInspector.isAccessibilityTrusted
        let hasFDA = FinderAXInspector.hasFullDiskAccess

        let startStep: OnboardingPermissionStep
        if let requestedStep {
            startStep = requestedStep
            isTwoStepFlow = (requestedStep == .accessibility && !hasFDA)
        } else if !hasAX {
            startStep = .accessibility
            isTwoStepFlow = !hasFDA
        } else if !hasFDA {
            startStep = .fullDiskAccess
            isTwoStepFlow = false
        } else {
            onPermissionGranted?()
            closeOnboarding()
            return
        }

        isTransitioningStep = false
        currentStep = startStep
        OnboardingState.markPendingWelcomeAfterSetup()
        arrowView.isHidden = false
        pillView.configureForStep(startStep, showStepNumbers: isTwoStepFlow)

        openSettings(for: startStep)
        positionNearSystemSettingsOrCenter()

        window?.alphaValue = 0
        window?.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.22
            ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
            window?.animator().alphaValue = 1.0
        }

        // Re-align once System Settings finishes opening/resizing
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.55) { [weak self] in
            self?.positionNearSystemSettingsOrCenter()
        }

        startPermissionWatcher()
        installEscapeKeyMonitor()
    }

    public func closeOnboarding() {
        stopPermissionWatcher()
        removeEscapeKeyMonitor()
        window?.orderOut(nil)
        onClose?()
    }

    // MARK: - Adaptive Non-Overlapping Placement

    private func openSettings(for step: OnboardingPermissionStep) {
        if step == .accessibility {
            FinderAXInspector.checkAccessibilityTrusted(prompt: false)
        }
        if let url = URL(string: step.settingsURLString) {
            NSWorkspace.shared.open(url)
        }
    }

    private func positionNearSystemSettingsOrCenter() {
        guard let window else { return }
        let settingsRect = findSystemSettingsWindowCocoaRect()
        let screen: NSScreen = {
            if let rect = settingsRect {
                let center = CGPoint(x: rect.midX, y: rect.midY)
                if let matched = NSScreen.screens.first(where: { $0.frame.contains(center) }) {
                    return matched
                }
            }
            return NSScreen.main ?? NSScreen.screens[0]
        }()

        let placement = OnboardingPositioner.placement(
            settingsRect: settingsRect,
            visibleFrame: screen.visibleFrame
        )
        window.setFrame(placement.windowFrame, display: true)
        rootView.frame = NSRect(origin: .zero, size: placement.windowFrame.size)
        pillView.frame = placement.pillFrameInWindow
        arrowView.mode = placement.arrowMode
        arrowView.frame = placement.arrowFrameInWindow
    }

    private func findSystemSettingsWindowCocoaRect() -> CGRect? {
        guard let list = CGWindowListCopyWindowInfo(
            [.optionOnScreenOnly, .excludeDesktopElements],
            kCGNullWindowID
        ) as? [[String: Any]] else {
            return nil
        }

        let primaryMaxY = NSScreen.screens.first?.frame.maxY ?? NSScreen.main?.frame.maxY ?? 0
        let settingsNames: Set<String> = ["System Settings", "System Preferences", "システム設定", "システム環境設定"]

        for info in list {
            guard let owner = info[kCGWindowOwnerName as String] as? String,
                  settingsNames.contains(owner),
                  let layer = info[kCGWindowLayer as String] as? Int, layer == 0,
                  let boundsDict = info[kCGWindowBounds as String] as? NSDictionary,
                  let cgRect = CGRect(dictionaryRepresentation: boundsDict),
                  cgRect.width >= 400, cgRect.height >= 300 else {
                continue
            }
            let cocoaY = primaryMaxY - (cgRect.origin.y + cgRect.height)
            return CGRect(x: cgRect.origin.x, y: cocoaY, width: cgRect.width, height: cgRect.height)
        }
        return nil
    }

    // MARK: - Watcher & Escape Monitor (Active ONLY While Visible)

    private func startPermissionWatcher() {
        guard permissionCheckTimer == nil else { return }
        permissionCheckTimer = Timer.scheduledTimer(withTimeInterval: 0.8, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.checkPermission()
            }
        }
    }

    private func stopPermissionWatcher() {
        permissionCheckTimer?.invalidate()
        permissionCheckTimer = nil
    }

    private func handleDragEnded() {
        checkPermission()
        if currentStep == .fullDiskAccess {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
                guard let self, self.currentStep == .fullDiskAccess else { return }
                let granted = FinderAXInspector.hasFullDiskAccess
                self.arrowView.isHidden = granted
                self.pillView.showQuitAndReopenHint(granted: granted)
            }
        }
    }

    private func checkPermission() {
        guard !isTransitioningStep else { return }

        switch currentStep {
        case .accessibility:
            guard FinderAXInspector.isAccessibilityTrusted else { return }
            onPermissionGranted?()

            if !FinderAXInspector.hasFullDiskAccess {
                isTransitioningStep = true
                arrowView.isHidden = true
                pillView.showGrantedState(message: L10n.string("onboarding.accessibilityGrantedNext"))

                DispatchQueue.main.asyncAfter(deadline: .now() + 0.70) { [weak self] in
                    guard let self else { return }
                    self.currentStep = .fullDiskAccess
                    self.arrowView.isHidden = false
                    self.pillView.configureForStep(.fullDiskAccess, showStepNumbers: self.isTwoStepFlow)
                    self.openSettings(for: .fullDiskAccess)
                    self.isTransitioningStep = false
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { [weak self] in
                        self?.positionNearSystemSettingsOrCenter()
                    }
                }
            } else {
                completeOnboardingWithMessage(L10n.string("onboarding.allGranted"))
            }

        case .fullDiskAccess:
            guard FinderAXInspector.hasFullDiskAccess else { return }
            isTransitioningStep = true
            stopPermissionWatcher()
            OnboardingState.markPendingWelcomeAfterSetup()
            arrowView.isHidden = true
            pillView.showQuitAndReopenHint(granted: true)
            onPermissionGranted?()
        }
    }

    private func completeOnboardingWithMessage(_ message: String) {
        isTransitioningStep = true
        stopPermissionWatcher()
        OnboardingState.clearPendingWelcome()
        arrowView.isHidden = true
        pillView.showGrantedState(message: message)

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.75) { [weak self] in
            guard let self, let win = self.window else { return }
            NSAnimationContext.runAnimationGroup({ ctx in
                ctx.duration = 0.22
                win.animator().alphaValue = 0
            }, completionHandler: {
                Task { @MainActor in
                    let completionCallback = self.onAllPermissionsCompleted
                    self.closeOnboarding()
                    completionCallback?()
                }
            })
        }
    }

    private func installEscapeKeyMonitor() {
        removeEscapeKeyMonitor()
        localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown]) { [weak self] event in
            if event.keyCode == 53 {
                self?.closeOnboarding()
                return nil
            }
            return event
        }
    }

    private func removeEscapeKeyMonitor() {
        if let localKeyMonitor {
            NSEvent.removeMonitor(localKeyMonitor)
            self.localKeyMonitor = nil
        }
    }
}
