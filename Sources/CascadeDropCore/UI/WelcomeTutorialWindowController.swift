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

/// Lightweight Pure AppKit "You're All Set!" quick tutorial window shown once right after
/// Accessibility + Full Disk Access setup (including after macOS "Quit & Reopen").
/// Uses Liquid Glass on macOS 26+ (falling back to dark glassmorphism on macOS 14–15),
/// zero timers, and releases all resources when closed (0.0% idle CPU).
@MainActor
public final class WelcomeTutorialWindowController: NSWindowController, NSWindowDelegate {
    public var onClose: (() -> Void)?

    private let glassSurface = LiquidGlassSurfaceView(
        cornerRadius: 14,
        tintColor: NSColor(white: 0.10, alpha: 0.44),
        style: .regular,
        flipped: true
    )
    private let startButton = NSButton(title: L10n.string("welcome.startButton"), target: nil, action: nil)

    public init() {
        let rect = NSRect(x: 0, y: 0, width: 460, height: 410)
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
    }

    public func windowWillClose(_ notification: Notification) {
        onClose?()
    }

    private func setupUI(in rect: NSRect) {
        glassSurface.frame = rect
        window?.contentView = glassSurface
        glassSurface.layoutSubtreeIfNeeded()

        let content = glassSurface.contentContainer

        // Header badge + title
        let badge = NSView(frame: NSRect(x: 24, y: 30, width: 42, height: 42))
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
        titleLabel.frame = NSRect(x: 78, y: 29, width: rect.width - 102, height: 24)
        content.addSubview(titleLabel)

        let subtitleLabel = NSTextField(labelWithString: L10n.string("welcome.subtitle"))
        subtitleLabel.font = NSFont.systemFont(ofSize: 12, weight: .regular)
        subtitleLabel.textColor = NSColor(white: 1.0, alpha: 0.68)
        subtitleLabel.lineBreakMode = .byWordWrapping
        subtitleLabel.maximumNumberOfLines = 2
        subtitleLabel.frame = NSRect(x: 78, y: 54, width: rect.width - 102, height: 32)
        content.addSubview(subtitleLabel)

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

        var y: CGFloat = 100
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
