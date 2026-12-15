import AppKit
import QuartzCore

public enum OnboardingState {
    private static let pendingWelcomeKey = "CascadeDrop.pendingWelcomeAfterSetup"

    public static func markPendingWelcomeAfterSetup(defaults: UserDefaults = .standard) {
        defaults.set(true, forKey: pendingWelcomeKey)
    }

    @discardableResult
    public static func consumePendingWelcomeAfterSetup(defaults: UserDefaults = .standard) -> Bool {
        guard defaults.bool(forKey: pendingWelcomeKey) else { return false }
        defaults.set(false, forKey: pendingWelcomeKey)
        return true
    }

    public static func clearPendingWelcome(defaults: UserDefaults = .standard) {
        defaults.set(false, forKey: pendingWelcomeKey)
    }
}

/// Self-playing Pure AppKit + Core Animation miniature walkthrough inside the Welcome window.
/// Visually demonstrates drag -> hover -> cascade -> drop slot -> landing -> reverse dismissal
/// in a 4.2s seamless loop with zero video assets and zero timers once stopped.
@MainActor
private final class WelcomeDemoAnimationView: NSView {
    override var isFlipped: Bool { true }

    private let bgGradient = CAGradientLayer()
    private let folderHighlightLayer = CALayer()
    private let folderIconView = NSImageView()
    private let folderLabel = NSTextField(labelWithString: "Clients")

    private let panel1 = CALayer()
    private let panel1Row1Highlight = CALayer()

    private let panel2 = CALayer()
    private let panel2DropSlot = CALayer()
    private let panel2ConfirmedBar = CALayer()
    private let panel2ConfirmedNow = CALayer()
    private let panel2RowsContainer = CALayer()

    private let draggedFileLayer = CALayer()
    private let cursorBadgeLayer = CALayer()

    private var animationGeneration: UInt64 = 0
    private var scheduledWorkItems: [DispatchWorkItem] = []

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setupStage()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setupStage() {
        wantsLayer = true
        layer?.cornerRadius = 12
        layer?.cornerCurve = .continuous
        layer?.masksToBounds = true
        layer?.borderWidth = 0.75
        layer?.borderColor = NSColor(white: 1.0, alpha: 0.16).cgColor

        bgGradient.colors = [
            NSColor(red: 0.10, green: 0.18, blue: 0.34, alpha: 1.0).cgColor,
            NSColor(red: 0.18, green: 0.12, blue: 0.28, alpha: 1.0).cgColor,
            NSColor(red: 0.08, green: 0.11, blue: 0.20, alpha: 1.0).cgColor
        ]
        bgGradient.startPoint = CGPoint(x: 0, y: 0)
        bgGradient.endPoint = CGPoint(x: 1, y: 1)
        layer?.addSublayer(bgGradient)

        // Desktop Folder on the right
        folderHighlightLayer.cornerRadius = 8
        folderHighlightLayer.cornerCurve = .continuous
        folderHighlightLayer.backgroundColor = NSColor.clear.cgColor
        layer?.addSublayer(folderHighlightLayer)

        folderIconView.image = IconCache.shared.badgeIcon(utTypeIdentifier: "public.folder", isDirectory: true)
        folderIconView.imageScaling = .scaleProportionallyUpOrDown
        addSubview(folderIconView)

        folderLabel.font = NSFont.systemFont(ofSize: 10, weight: .medium)
        folderLabel.textColor = NSColor(white: 1.0, alpha: 0.88)
        folderLabel.alignment = .center
        folderLabel.isEditable = false
        folderLabel.isBezeled = false
        folderLabel.drawsBackground = false
        addSubview(folderLabel)

        // Mini Cascade Panel 1
        configureMiniPanel(panel1)
        panel1Row1Highlight.cornerRadius = 4
        panel1Row1Highlight.cornerCurve = .continuous
        panel1Row1Highlight.backgroundColor = NSColor.clear.cgColor
        panel1.addSublayer(panel1Row1Highlight)
        for i in 0..<3 {
            let dot = CALayer()
            dot.frame = CGRect(x: 10, y: 11 + CGFloat(i) * 20, width: 10, height: 8)
            dot.cornerRadius = 2
            dot.backgroundColor = NSColor(red: 0.30, green: 0.68, blue: 1.0, alpha: 0.92).cgColor
            panel1.addSublayer(dot)

            let bar = CALayer()
            let barW: CGFloat = (i == 1) ? 62 : (i == 0 ? 48 : 54)
            bar.frame = CGRect(x: 25, y: 12 + CGFloat(i) * 20, width: barW, height: 6)
            bar.cornerRadius = 3
            bar.backgroundColor = NSColor(white: 1.0, alpha: 0.72).cgColor
            panel1.addSublayer(bar)

            let chev = CALayer()
            chev.frame = CGRect(x: 106, y: 13 + CGFloat(i) * 20, width: 4, height: 4)
            chev.cornerRadius = 2
            chev.backgroundColor = NSColor(white: 1.0, alpha: 0.40).cgColor
            panel1.addSublayer(chev)
        }
        layer?.addSublayer(panel1)

        // Mini Cascade Panel 2 (Leaf with Drop Slot)
        configureMiniPanel(panel2)
        panel2DropSlot.cornerRadius = 4
        panel2DropSlot.cornerCurve = .continuous
        panel2DropSlot.opacity = 0
        panel2.addSublayer(panel2DropSlot)

        panel2ConfirmedBar.cornerRadius = 3
        panel2ConfirmedBar.backgroundColor = NSColor.white.cgColor
        panel2ConfirmedBar.opacity = 0
        panel2DropSlot.addSublayer(panel2ConfirmedBar)

        panel2ConfirmedNow.cornerRadius = 2.5
        panel2ConfirmedNow.backgroundColor = NSColor(white: 1.0, alpha: 0.75).cgColor
        panel2ConfirmedNow.opacity = 0
        panel2DropSlot.addSublayer(panel2ConfirmedNow)

        panel2.addSublayer(panel2RowsContainer)
        for i in 0..<2 {
            let docIcon = CALayer()
            docIcon.frame = CGRect(x: 10, y: 4 + CGFloat(i) * 22, width: 9, height: 11)
            docIcon.cornerRadius = 2
            docIcon.backgroundColor = NSColor(white: 1.0, alpha: 0.85).cgColor
            panel2RowsContainer.addSublayer(docIcon)

            let nameBar = CALayer()
            nameBar.frame = CGRect(x: 24, y: 7 + CGFloat(i) * 22, width: i == 0 ? 74 : 58, height: 5.5)
            nameBar.cornerRadius = 2.75
            nameBar.backgroundColor = NSColor(white: 1.0, alpha: 0.68).cgColor
            panel2RowsContainer.addSublayer(nameBar)

            let dateBar = CALayer()
            dateBar.frame = CGRect(x: 122, y: 7 + CGFloat(i) * 22, width: 22, height: 5)
            dateBar.cornerRadius = 2.5
            dateBar.backgroundColor = NSColor(white: 1.0, alpha: 0.36).cgColor
            panel2RowsContainer.addSublayer(dateBar)
        }
        layer?.addSublayer(panel2)

        // Draggable mini PDF file card
        draggedFileLayer.cornerRadius = 4
        draggedFileLayer.cornerCurve = .continuous
        draggedFileLayer.backgroundColor = NSColor(white: 0.96, alpha: 0.96).cgColor
        draggedFileLayer.shadowColor = NSColor.black.cgColor
        draggedFileLayer.shadowOpacity = 0.45
        draggedFileLayer.shadowRadius = 5
        draggedFileLayer.shadowOffset = CGSize(width: 0, height: 2)

        let pdfStripe = CALayer()
        pdfStripe.frame = CGRect(x: 3, y: 4, width: 12, height: 4)
        pdfStripe.cornerRadius = 1.5
        pdfStripe.backgroundColor = NSColor(red: 0.92, green: 0.28, blue: 0.24, alpha: 1.0).cgColor
        draggedFileLayer.addSublayer(pdfStripe)

        let pdfLine1 = CALayer()
        pdfLine1.frame = CGRect(x: 3, y: 11, width: 12, height: 2)
        pdfLine1.cornerRadius = 1
        pdfLine1.backgroundColor = NSColor(white: 0.55, alpha: 0.65).cgColor
        draggedFileLayer.addSublayer(pdfLine1)

        let pdfLine2 = CALayer()
        pdfLine2.frame = CGRect(x: 3, y: 15, width: 8, height: 2)
        pdfLine2.cornerRadius = 1
        pdfLine2.backgroundColor = NSColor(white: 0.55, alpha: 0.50).cgColor
        draggedFileLayer.addSublayer(pdfLine2)

        layer?.addSublayer(draggedFileLayer)

        // Subtle pointer dot accompanying the dragged file
        cursorBadgeLayer.cornerRadius = 4
        cursorBadgeLayer.backgroundColor = NSColor.white.cgColor
        cursorBadgeLayer.borderWidth = 1.2
        cursorBadgeLayer.borderColor = NSColor.black.withAlphaComponent(0.55).cgColor
        layer?.addSublayer(cursorBadgeLayer)
    }

    private func configureMiniPanel(_ panel: CALayer) {
        panel.cornerRadius = 9
        panel.cornerCurve = .continuous
        panel.backgroundColor = NSColor(white: 0.14, alpha: 0.76).cgColor
        panel.borderWidth = 0.75
        panel.borderColor = NSColor(white: 1.0, alpha: 0.22).cgColor
        panel.shadowColor = NSColor.black.cgColor
        panel.shadowOpacity = 0.35
        panel.shadowRadius = 8
        panel.shadowOffset = CGSize(width: 0, height: 3)
        panel.opacity = 0
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)

        bgGradient.frame = bounds

        let folderX: CGFloat = bounds.width - 68
        let folderY: CGFloat = 24
        folderHighlightLayer.frame = CGRect(x: folderX - 6, y: folderY - 4, width: 52, height: 54)
        folderIconView.frame = NSRect(x: folderX + 4, y: folderY, width: 32, height: 32)
        folderLabel.frame = NSRect(x: folderX - 6, y: folderY + 32, width: 52, height: 14)

        panel1.frame = CGRect(x: folderX - 134, y: 24, width: 120, height: 70)
        panel1Row1Highlight.frame = CGRect(x: 5, y: 25, width: 110, height: 18)

        panel2.frame = CGRect(x: folderX - 298, y: 34, width: 156, height: 78)
        panel2DropSlot.frame = CGRect(x: 5, y: 5, width: 146, height: 20)
        panel2ConfirmedBar.frame = CGRect(x: 24, y: 7, width: 70, height: 6)
        panel2ConfirmedNow.frame = CGRect(x: 118, y: 7.5, width: 22, height: 5)
        panel2RowsContainer.frame = CGRect(x: 0, y: 7, width: 156, height: 50)

        draggedFileLayer.bounds = CGRect(x: 0, y: 0, width: 18, height: 22)
        cursorBadgeLayer.bounds = CGRect(x: 0, y: 0, width: 8, height: 8)
        CATransaction.commit()
    }

    func startLoop() {
        stopLoop()
        layoutSubtreeIfNeeded()
        animationGeneration &+= 1
        runCycle(generation: animationGeneration)
    }

    func stopLoop() {
        animationGeneration &+= 1
        for item in scheduledWorkItems {
            item.cancel()
        }
        scheduledWorkItems.removeAll()
        for sub in [panel1, panel2, panel2DropSlot, panel2RowsContainer, draggedFileLayer, cursorBadgeLayer, folderHighlightLayer] {
            sub.removeAllAnimations()
        }
    }

    private func schedule(after delay: TimeInterval, generation: UInt64, _ block: @escaping @MainActor () -> Void) {
        let item = DispatchWorkItem { [weak self] in
            guard let self, self.animationGeneration == generation else { return }
            block()
        }
        scheduledWorkItems.append(item)
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
    }

    private func runCycle(generation: UInt64) {
        let folderCenter = CGPoint(x: bounds.width - 48, y: 40)
        let startPos = CGPoint(x: bounds.width - 48, y: 108)
        let panel1RowPos = CGPoint(x: panel1.frame.midX, y: panel1.frame.minY + 34)
        let panel2HoverPos = CGPoint(x: panel2.frame.midX + 12, y: panel2.frame.minY + 46)
        let slotLandingPos = CGPoint(x: panel2.frame.minX + 18, y: panel2.frame.minY + 15)

        // Reset instantaneously
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        folderHighlightLayer.backgroundColor = NSColor.clear.cgColor
        panel1.opacity = 0
        panel1.transform = CATransform3DIdentity
        panel1Row1Highlight.backgroundColor = NSColor.clear.cgColor

        panel2.opacity = 0
        panel2.transform = CATransform3DIdentity
        panel2DropSlot.opacity = 0
        panel2DropSlot.backgroundColor = NSColor.clear.cgColor
        panel2DropSlot.borderWidth = 0
        panel2ConfirmedBar.opacity = 0
        panel2ConfirmedNow.opacity = 0
        panel2RowsContainer.transform = CATransform3DIdentity

        draggedFileLayer.opacity = 1
        draggedFileLayer.transform = CATransform3DIdentity
        draggedFileLayer.position = startPos
        cursorBadgeLayer.opacity = 1
        cursorBadgeLayer.position = CGPoint(x: startPos.x - 10, y: startPos.y - 10)
        CATransaction.commit()

        // Step 1 (0.30s): Glide file onto root folder
        schedule(after: 0.30, generation: generation) {
            self.animateFileAndCursor(to: folderCenter, duration: 0.42)
        }
        schedule(after: 0.68, generation: generation) {
            CATransaction.begin()
            CATransaction.setAnimationDuration(0.14)
            self.folderHighlightLayer.backgroundColor = NSColor.controlAccentColor.withAlphaComponent(0.32).cgColor
            CATransaction.commit()
        }

        // Step 2 (0.88s): Spring open Panel 1
        schedule(after: 0.88, generation: generation) {
            self.animatePanelAppear(self.panel1)
        }

        // Step 3 (1.22s): Move file onto Panel 1's middle folder row
        schedule(after: 1.22, generation: generation) {
            self.animateFileAndCursor(to: panel1RowPos, duration: 0.38)
        }
        schedule(after: 1.54, generation: generation) {
            CATransaction.begin()
            CATransaction.setAnimationDuration(0.12)
            self.panel1Row1Highlight.backgroundColor = NSColor.controlAccentColor.cgColor
            CATransaction.commit()
        }

        // Step 4 (1.76s): Spring open Panel 2; Panel 1 row becomes ancestor gray
        schedule(after: 1.76, generation: generation) {
            self.animatePanelAppear(self.panel2)
            CATransaction.begin()
            CATransaction.setAnimationDuration(0.14)
            self.panel1Row1Highlight.backgroundColor = NSColor(white: 1.0, alpha: 0.16).cgColor
            CATransaction.commit()
        }

        // Step 5 (2.12s): Enter Panel 2 -> Drop Slot opens & pushes rows down
        schedule(after: 2.12, generation: generation) {
            self.animateFileAndCursor(to: panel2HoverPos, duration: 0.36)
        }
        schedule(after: 2.38, generation: generation) {
            let accent = NSColor.controlAccentColor
            CATransaction.begin()
            CATransaction.setAnimationDuration(0.18)
            self.panel2DropSlot.opacity = 1
            self.panel2DropSlot.backgroundColor = accent.withAlphaComponent(0.10).cgColor
            self.panel2DropSlot.borderWidth = 1.25
            self.panel2DropSlot.borderColor = accent.cgColor
            CATransaction.commit()

            let shift = CASpringAnimation(keyPath: "transform.translation.y")
            shift.fromValue = 0.0
            shift.toValue = 22.0
            shift.mass = 1.0
            shift.stiffness = 320
            shift.damping = 28
            shift.duration = shift.settlingDuration
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            self.panel2RowsContainer.transform = CATransform3DMakeTranslation(0, 22, 0)
            CATransaction.commit()
            self.panel2RowsContainer.add(shift, forKey: "miniSlotShift")
        }

        // Step 6 (2.78s): Suction landing into Drop Slot -> blue confirmation
        schedule(after: 2.78, generation: generation) {
            let fly = CASpringAnimation(keyPath: "position")
            fly.fromValue = NSValue(point: self.draggedFileLayer.position)
            fly.toValue = NSValue(point: slotLandingPos)
            fly.mass = 1.0
            fly.stiffness = 480
            fly.damping = 32
            fly.duration = 0.22

            let shrink = CASpringAnimation(keyPath: "transform")
            let endScale = CATransform3DMakeScale(0.55, 0.55, 1.0)
            shrink.fromValue = NSValue(caTransform3D: CATransform3DIdentity)
            shrink.toValue = NSValue(caTransform3D: endScale)
            shrink.mass = 1.0
            shrink.stiffness = 480
            shrink.damping = 32
            shrink.duration = 0.22

            CATransaction.begin()
            CATransaction.setDisableActions(true)
            self.draggedFileLayer.position = slotLandingPos
            self.draggedFileLayer.transform = endScale
            self.cursorBadgeLayer.opacity = 0
            CATransaction.commit()
            self.draggedFileLayer.add(fly, forKey: "miniFly")
            self.draggedFileLayer.add(shrink, forKey: "miniShrink")
        }
        schedule(after: 2.96, generation: generation) {
            CATransaction.begin()
            CATransaction.setAnimationDuration(0.16)
            self.panel2DropSlot.backgroundColor = NSColor.controlAccentColor.cgColor
            self.panel2DropSlot.borderWidth = 0
            self.panel2ConfirmedBar.opacity = 1
            self.panel2ConfirmedNow.opacity = 1
            self.draggedFileLayer.opacity = 0
            CATransaction.commit()
        }

        // Step 7 (3.55s): Reverse staggered cascade dismissal (Panel 2 -> Panel 1)
        schedule(after: 3.55, generation: generation) {
            self.animatePanelDismiss(self.panel2)
            CATransaction.begin()
            CATransaction.setAnimationDuration(0.14)
            self.folderHighlightLayer.backgroundColor = NSColor.clear.cgColor
            CATransaction.commit()
        }
        schedule(after: 3.68, generation: generation) {
            self.animatePanelDismiss(self.panel1)
        }

        // Loop smoothly
        schedule(after: 4.30, generation: generation) {
            self.scheduledWorkItems.removeAll()
            self.runCycle(generation: generation)
        }
    }

    private func animateFileAndCursor(to destination: CGPoint, duration: CFTimeInterval) {
        let cursorDest = CGPoint(x: destination.x - 10, y: destination.y - 10)
        CATransaction.begin()
        CATransaction.setAnimationDuration(duration)
        CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(name: .easeInEaseOut))
        draggedFileLayer.position = destination
        cursorBadgeLayer.position = cursorDest
        CATransaction.commit()
    }

    private func animatePanelAppear(_ panel: CALayer) {
        let startTransform = CATransform3DConcat(
            CATransform3DMakeScale(0.94, 0.94, 1.0),
            CATransform3DMakeTranslation(10, 0, 0)
        )
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        panel.opacity = 1
        panel.transform = CATransform3DIdentity
        CATransaction.commit()

        let spring = CASpringAnimation(keyPath: "transform")
        spring.fromValue = NSValue(caTransform3D: startTransform)
        spring.toValue = NSValue(caTransform3D: CATransform3DIdentity)
        spring.mass = 1.0
        spring.stiffness = 320
        spring.damping = 28
        spring.duration = spring.settlingDuration

        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 0.0
        fade.toValue = 1.0
        fade.duration = 0.16

        panel.add(spring, forKey: "miniPanelAppear")
        panel.add(fade, forKey: "miniPanelFade")
    }

    private func animatePanelDismiss(_ panel: CALayer) {
        let endTransform = CATransform3DConcat(
            CATransform3DMakeScale(0.96, 0.96, 1.0),
            CATransform3DMakeTranslation(6, 0, 0)
        )
        CATransaction.begin()
        CATransaction.setAnimationDuration(0.20)
        CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(name: .easeIn))
        panel.opacity = 0
        panel.transform = endTransform
        CATransaction.commit()
    }
}

/// Lightweight Pure AppKit "You're All Set!" quick tutorial window shown once right after
/// Accessibility + Full Disk Access setup (after macOS "Quit & Reopen").
/// Includes a self-playing miniature Core Animation demo; stops all animations and releases
/// resources immediately when closed (0.0% idle CPU).
@MainActor
public final class WelcomeTutorialWindowController: NSWindowController, NSWindowDelegate {
    public var onClose: (() -> Void)?

    private let glassSurface = LiquidGlassSurfaceView(
        cornerRadius: 14,
        tintColor: NSColor(white: 0.10, alpha: 0.44),
        style: .regular,
        flipped: true
    )
    private let demoView = WelcomeDemoAnimationView()
    private let startButton = NSButton(title: L10n.string("welcome.startButton"), target: nil, action: nil)

    public init() {
        let rect = NSRect(x: 0, y: 0, width: 468, height: 560)
        let window = NSWindow(
            contentRect: rect,
            styleMask: [.titled, .closable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.title = "CascadeDrop"
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.appearance = NSAppearance(named: .darkAqua)
        window.isOpaque = false
        window.backgroundColor = .clear
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        window.center()

        super.init(window: window)
        window.delegate = self
        setupUI(in: rect)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    public func showWelcome() {
        window?.center()
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
        demoView.startLoop()
    }

    public func windowWillClose(_ notification: Notification) {
        demoView.stopLoop()
        onClose?()
    }

    private func setupUI(in rect: NSRect) {
        glassSurface.frame = rect
        window?.contentView = glassSurface
        glassSurface.layoutSubtreeIfNeeded()

        let content = glassSurface.contentContainer

        // Header badge + title
        let badge = NSView(frame: NSRect(x: 24, y: 28, width: 42, height: 42))
        badge.wantsLayer = true
        badge.layer?.cornerRadius = 11
        badge.layer?.cornerCurve = .continuous
        badge.layer?.backgroundColor = NSColor.systemGreen.withAlphaComponent(0.20).cgColor
        badge.layer?.borderWidth = 1.0
        badge.layer?.borderColor = NSColor.systemGreen.withAlphaComponent(0.45).cgColor
        content.addSubview(badge)

        let checkCfg = NSImage.SymbolConfiguration(pointSize: 20, weight: .semibold)
        let checkImg = NSImage(systemSymbolName: "checkmark.circle.fill", accessibilityDescription: nil)?
            .withSymbolConfiguration(checkCfg)
        checkImg?.isTemplate = true
        let checkView = NSImageView(frame: NSRect(x: 9, y: 9, width: 24, height: 24))
        checkView.image = checkImg
        checkView.contentTintColor = NSColor.systemGreen
        badge.addSubview(checkView)

        let titleLabel = NSTextField(labelWithString: L10n.string("welcome.title"))
        titleLabel.font = NSFont.systemFont(ofSize: 18, weight: .semibold)
        titleLabel.textColor = NSColor(white: 1.0, alpha: 0.96)
        titleLabel.frame = NSRect(x: 78, y: 27, width: rect.width - 102, height: 24)
        content.addSubview(titleLabel)

        let subtitleLabel = NSTextField(labelWithString: L10n.string("welcome.subtitle"))
        subtitleLabel.font = NSFont.systemFont(ofSize: 12, weight: .regular)
        subtitleLabel.textColor = NSColor(white: 1.0, alpha: 0.68)
        subtitleLabel.lineBreakMode = .byWordWrapping
        subtitleLabel.maximumNumberOfLines = 2
        subtitleLabel.frame = NSRect(x: 78, y: 52, width: rect.width - 102, height: 32)
        content.addSubview(subtitleLabel)

        // Self-playing miniature Core Animation visual guide
        demoView.frame = NSRect(x: 24, y: 94, width: rect.width - 48, height: 138)
        content.addSubview(demoView)

        // 3 Mini Tutorial Cards
        let steps: [(symbol: String, tint: NSColor, title: String, desc: String)] = [
            (
                "cursorarrow.motionlines",
                NSColor.controlAccentColor,
                L10n.string("welcome.step1.title"),
                L10n.string("welcome.step1.desc")
            ),
            (
                "folder.fill.badge.plus",
                NSColor(red: 0.35, green: 0.72, blue: 1.0, alpha: 1.0),
                L10n.string("welcome.step2.title"),
                L10n.string("welcome.step2.desc")
            ),
            (
                "checkmark.shield.fill",
                NSColor.systemGreen,
                L10n.string("welcome.step3.title"),
                L10n.string("welcome.step3.desc")
            )
        ]

        var y: CGFloat = 246
        for step in steps {
            let card = makeStepCard(
                frame: NSRect(x: 24, y: y, width: rect.width - 48, height: 76),
                symbolName: step.symbol,
                tint: step.tint,
                title: step.title,
                description: step.desc
            )
            content.addSubview(card)
            y += 86
        }

        // Primary CTA button
        startButton.bezelStyle = .rounded
        startButton.keyEquivalent = "\r"
        startButton.target = self
        startButton.action = #selector(handleStart)
        let btnW = max(118, ceil(startButton.attributedTitle.size().width) + 32)
        startButton.frame = NSRect(x: rect.width - btnW - 24, y: rect.height - 44, width: btnW, height: 28)
        content.addSubview(startButton)
    }

    private func makeStepCard(
        frame: NSRect,
        symbolName: String,
        tint: NSColor,
        title: String,
        description: String
    ) -> NSView {
        let card = FlippedView(frame: frame)
        card.wantsLayer = true
        card.layer?.cornerRadius = 11
        card.layer?.cornerCurve = .continuous
        card.layer?.backgroundColor = NSColor(white: 1.0, alpha: 0.06).cgColor
        card.layer?.borderWidth = 0.75
        card.layer?.borderColor = NSColor(white: 1.0, alpha: 0.12).cgColor

        let iconBG = NSView(frame: NSRect(x: 12, y: 20, width: 36, height: 36))
        iconBG.wantsLayer = true
        iconBG.layer?.cornerRadius = 9
        iconBG.layer?.cornerCurve = .continuous
        iconBG.layer?.backgroundColor = tint.withAlphaComponent(0.16).cgColor
        card.addSubview(iconBG)

        let cfg = NSImage.SymbolConfiguration(pointSize: 16, weight: .semibold)
        let img = NSImage(systemSymbolName: symbolName, accessibilityDescription: nil)?
            .withSymbolConfiguration(cfg)
        img?.isTemplate = true
        let iv = NSImageView(frame: NSRect(x: 7, y: 7, width: 22, height: 22))
        iv.image = img
        iv.contentTintColor = tint
        iconBG.addSubview(iv)

        let titleField = NSTextField(labelWithString: title)
        titleField.font = NSFont.systemFont(ofSize: 13, weight: .semibold)
        titleField.textColor = NSColor(white: 1.0, alpha: 0.94)
        titleField.frame = NSRect(x: 58, y: 11, width: frame.width - 70, height: 18)
        card.addSubview(titleField)

        let descField = NSTextField(labelWithString: description)
        descField.font = NSFont.systemFont(ofSize: 11.5, weight: .regular)
        descField.textColor = NSColor(white: 1.0, alpha: 0.65)
        descField.lineBreakMode = .byWordWrapping
        descField.maximumNumberOfLines = 2
        descField.frame = NSRect(x: 58, y: 31, width: frame.width - 70, height: 36)
        card.addSubview(descField)

        return card
    }

    @objc private func handleStart() {
        window?.close()
    }
}
