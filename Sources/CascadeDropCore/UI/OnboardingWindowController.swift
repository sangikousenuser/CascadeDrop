import AppKit
import QuartzCore

/// Resolves the `.app` bundle or Mach-O executable URL to drag into
/// macOS System Settings > Privacy & Security > Accessibility.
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

/// Renders a crisp rounded-square CascadeDrop icon (used both in the pill and as the drag image).
@MainActor
private func renderCascadeDropAppIcon(size: CGFloat = 44) -> NSImage {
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

/// Curly upward-pointing blue arrow matching the minimal macOS permission prompt style.
@MainActor
private final class CurlyArrowView: NSView {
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
        // AppKit non-flipped coordinates (origin at bottom-left)
        let w = bounds.width
        let h = bounds.height
        let cx = w * 0.5

        // Graceful upward loop-de-loop curve from bottom toward top
        let shaft = CGMutablePath()
        shaft.move(to: CGPoint(x: cx - 2, y: 2))
        shaft.addCurve(
            to: CGPoint(x: cx + 10, y: h * 0.44),
            control1: CGPoint(x: cx - 10, y: h * 0.28),
            control2: CGPoint(x: cx + 12, y: h * 0.24)
        )
        shaft.addCurve(
            to: CGPoint(x: cx - 6, y: h * 0.48),
            control1: CGPoint(x: cx + 8, y: h * 0.62),
            control2: CGPoint(x: cx - 10, y: h * 0.60)
        )
        shaft.addCurve(
            to: CGPoint(x: cx - 1, y: h - 6),
            control1: CGPoint(x: cx - 4, y: h * 0.34),
            control2: CGPoint(x: cx + 2, y: h * 0.72)
        )
        shaftLayer.path = shaft

        // Crisp open chevron arrowhead at top
        let tip = CGPoint(x: cx - 1, y: h - 4)
        let head = CGMutablePath()
        head.move(to: CGPoint(x: tip.x - 7, y: tip.y - 8))
        head.addLine(to: tip)
        head.addLine(to: CGPoint(x: tip.x + 7, y: tip.y - 7))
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
            return showStepNumbers
                ? "1/2  Drag this icon into the list above"
                : "Drag this icon into the list above"
        case .fullDiskAccess:
            return showStepNumbers
                ? "2/2  Drag this icon into Full Disk Access"
                : "Drag this icon into Full Disk Access"
        }
    }
}

/// Interactive translucent pill that initiates a native file drag (`NSDraggingSource`)
/// when dragged from the app icon or pill body.
@MainActor
private final class DragPermissionPillView: NSView, NSDraggingSource {
    let targetURL: URL
    var onCloseClicked: (() -> Void)?
    var onDragEnded: (() -> Void)?
    var onRelaunchClicked: (() -> Void)?

    private let visualEffect = NSVisualEffectView()
    private let tintLayer = CALayer()
    private let borderLayer = CALayer()
    private let iconView = NSImageView()
    private let label = NSTextField(labelWithString: "Drag this icon into the list above")
    private let relaunchButton = NSButton(title: "再起動", target: nil, action: nil)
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
        if !closeButton.isHidden, closeButton.frame.contains(local) {
            return closeButton
        }
        if !relaunchButton.isHidden, relaunchButton.frame.contains(local) {
            return relaunchButton
        }
        return self
    }

    init(targetURL: URL) {
        self.targetURL = targetURL
        self.appIconImage = renderCascadeDropAppIcon(size: 44)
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

        visualEffect.material = .hudWindow
        visualEffect.blendingMode = .behindWindow
        visualEffect.state = .active
        visualEffect.appearance = NSAppearance(named: .darkAqua)
        visualEffect.wantsLayer = true
        visualEffect.layer?.cornerRadius = 22
        visualEffect.layer?.cornerCurve = .continuous
        visualEffect.layer?.masksToBounds = true
        addSubview(visualEffect)

        tintLayer.backgroundColor = NSColor(white: 0.26, alpha: 0.56).cgColor
        tintLayer.cornerRadius = 22
        tintLayer.cornerCurve = .continuous
        visualEffect.layer?.addSublayer(tintLayer)

        borderLayer.borderWidth = 0.75
        borderLayer.borderColor = NSColor(white: 1.0, alpha: 0.22).cgColor
        borderLayer.cornerRadius = 22
        borderLayer.cornerCurve = .continuous
        visualEffect.layer?.addSublayer(borderLayer)

        iconView.image = appIconImage
        iconView.imageScaling = .scaleProportionallyUpOrDown
        iconView.wantsLayer = true
        iconView.layer?.shadowColor = NSColor.black.cgColor
        iconView.layer?.shadowOpacity = 0.25
        iconView.layer?.shadowRadius = 4
        iconView.layer?.shadowOffset = CGSize(width: 0, height: -1)
        addSubview(iconView)

        label.font = NSFont.systemFont(ofSize: 13, weight: .medium)
        label.textColor = NSColor(white: 1.0, alpha: 0.94)
        label.lineBreakMode = .byWordWrapping
        label.maximumNumberOfLines = 2
        label.isEditable = false
        label.isBezeled = false
        label.drawsBackground = false
        addSubview(label)

        relaunchButton.bezelStyle = .inline
        relaunchButton.font = NSFont.systemFont(ofSize: 11.5, weight: .semibold)
        relaunchButton.contentTintColor = .white
        relaunchButton.isHidden = true
        relaunchButton.target = self
        relaunchButton.action = #selector(handleRelaunch)
        addSubview(relaunchButton)

        let closeCfg = NSImage.SymbolConfiguration(pointSize: 10, weight: .semibold)
        let closeImg = NSImage(systemSymbolName: "xmark", accessibilityDescription: "Close")?
            .withSymbolConfiguration(closeCfg)
        closeImg?.isTemplate = true
        closeButton.image = closeImg
        closeButton.isBordered = false
        closeButton.contentTintColor = NSColor(white: 1.0, alpha: 0.45)
        closeButton.target = self
        closeButton.action = #selector(handleClose)
        addSubview(closeButton)
    }

    override func layout() {
        super.layout()
        visualEffect.frame = bounds
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        tintLayer.frame = visualEffect.bounds
        borderLayer.frame = visualEffect.bounds
        CATransaction.commit()

        let h = bounds.height
        let w = bounds.width

        iconView.frame = NSRect(x: 10, y: floor((h - 44) * 0.5), width: 44, height: 44)
        closeButton.frame = NSRect(x: w - 26, y: h - 24, width: 16, height: 16)

        let labelX: CGFloat = 66
        var rightEdge = w - 30
        if !relaunchButton.isHidden {
            let btnW: CGFloat = 64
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
        if closeButton.frame.contains(local) {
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
        let dragImg = renderCascadeDropAppIcon(size: 48)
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
            label.stringValue = "「Quit & Reopen」を押してください"
        } else {
            label.stringValue = "ONにして「Quit & Reopen」を押してください"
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

/// Minimal floating drag-to-grant Accessibility prompt modeled after a clean floating pill
/// + upward curly arrow anchored over the bottom of macOS System Settings.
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

    private static let panelWidth: CGFloat = 408
    private static let pillHeight: CGFloat = 68
    private static let arrowHeight: CGFloat = 54
    private static let totalHeight: CGFloat = 144

    public init(targetURL: URL = AccessibilityTargetResolver.targetURL()) {
        self.targetURL = targetURL
        self.pillView = DragPermissionPillView(targetURL: targetURL)

        let panel = OnboardingPanel(
            contentRect: NSRect(x: 0, y: 0, width: Self.panelWidth, height: Self.totalHeight),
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
        rootView.frame = NSRect(x: 0, y: 0, width: Self.panelWidth, height: Self.totalHeight)
        rootView.wantsLayer = true
        rootView.pillView = pillView
        panel.contentView = rootView

        pillView.frame = NSRect(x: 12, y: 12, width: Self.panelWidth - 24, height: Self.pillHeight)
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

        // Position curly arrow rising right above the app icon on the left side of the pill
        arrowView.frame = NSRect(x: 24, y: 12 + Self.pillHeight - 2, width: 44, height: Self.arrowHeight)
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

        // Re-align once System Settings finishes opening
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

    // MARK: - Positioning over System Settings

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
        if let settingsRect = findSystemSettingsWindowCocoaRect() {
            // Place floating pill near the bottom-center of the System Settings right pane
            let x = floor(settingsRect.minX + settingsRect.width * 0.62 - Self.panelWidth * 0.5)
            let y = floor(settingsRect.minY + 14)
            let clamped = clampToMainScreen(origin: CGPoint(x: x, y: y))
            window.setFrameOrigin(clamped)
            return
        }

        let visible = (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1280, height: 800)
        let x = floor(visible.midX - Self.panelWidth * 0.5)
        let y = floor(visible.minY + visible.height * 0.16)
        window.setFrameOrigin(CGPoint(x: x, y: y))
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

    private func clampToMainScreen(origin: CGPoint) -> CGPoint {
        let visible = (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1280, height: 800)
        let x = min(max(origin.x, visible.minX + 12), visible.maxX - Self.panelWidth - 12)
        let y = min(max(origin.y, visible.minY + 12), visible.maxY - Self.totalHeight - 12)
        return CGPoint(x: x, y: y)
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
        // On Full Disk Access, macOS prompts "Quit & Reopen".
        // Always prompt the user to click Quit & Reopen (Welcome tutorial appears AFTER relaunch).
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
                pillView.showGrantedState(message: "Accessibility granted! Next: Full Disk Access")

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
                completeOnboardingWithMessage("All permissions granted!")
            }

        case .fullDiskAccess:
            guard FinderAXInspector.hasFullDiskAccess else { return }
            // Keep pendingWelcomeAfterSetup = true and wait for the user to press
            // macOS's "Quit & Reopen" (or the fallback Relaunch button) before showing the tutorial.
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
