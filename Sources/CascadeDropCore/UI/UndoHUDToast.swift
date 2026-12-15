import AppKit
import QuartzCore

/// Lightweight Liquid Glass HUD pill shown slightly below screen center when `⌘Z` restores
/// a file moved by CascadeDrop. Uses GPU-composited Core Animation and zero idle resources.
@MainActor
public final class UndoHUDToast: NSPanel {
    public override var canBecomeKey: Bool { false }
    public override var canBecomeMain: Bool { false }

    private static let hudHeight: CGFloat = 42
    private static let minWidth: CGFloat = 190
    private static let maxWidth: CGFloat = 380
    private static let bleedInset: CGFloat = 14
    private static let holdDuration: TimeInterval = 1.65

    private let hostView = NSView()
    private let cardView = NSView()
    private let glassSurface = LiquidGlassSurfaceView(
        cornerRadius: 21,
        tintColor: NSColor(white: 0.08, alpha: 0.64),
        style: .regular,
        flipped: false
    )
    private let iconView = NSImageView()
    private let label = NSTextField(labelWithString: "")

    private var dismissWorkItem: DispatchWorkItem?
    private var animationToken: UInt64 = 0

    public init() {
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 260, height: Self.hudHeight + Self.bleedInset * 2),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: true
        )
        isOpaque = false
        backgroundColor = .clear
        level = NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue + 2)
        hasShadow = true
        ignoresMouseEvents = true
        hidesOnDeactivate = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        animationBehavior = .none
        isReleasedWhenClosed = false

        setupSubviews()
    }

    private func setupSubviews() {
        hostView.wantsLayer = true
        contentView = hostView

        cardView.wantsLayer = true
        hostView.addSubview(cardView)

        cardView.addSubview(glassSurface)
        let content = glassSurface.contentContainer

        let cfg = NSImage.SymbolConfiguration(pointSize: 15, weight: .semibold)
        let sym = NSImage(systemSymbolName: "arrow.uturn.backward.circle.fill", accessibilityDescription: "Undo")?
            .withSymbolConfiguration(cfg)
        sym?.isTemplate = true
        iconView.image = sym
        iconView.contentTintColor = NSColor.controlAccentColor
        iconView.imageScaling = .scaleProportionallyDown
        content.addSubview(iconView)

        label.font = NSFont.systemFont(ofSize: 13, weight: .medium)
        label.textColor = NSColor(white: 1.0, alpha: 0.94)
        label.lineBreakMode = .byTruncatingMiddle
        label.maximumNumberOfLines = 1
        label.isEditable = false
        label.isBezeled = false
        label.drawsBackground = false
        content.addSubview(label)
    }

    public func show(message: String) {
        dismissWorkItem?.cancel()
        animationToken &+= 1
        let token = animationToken

        label.stringValue = message
        let attrs: [NSAttributedString.Key: Any] = [.font: label.font ?? NSFont.systemFont(ofSize: 13, weight: .medium)]
        let textWidth = ceil((message as NSString).size(withAttributes: attrs).width)
        let cardWidth = min(max(textWidth + 14 + 20 + 8 + 18 + 6, Self.minWidth), Self.maxWidth)
        let cardSize = CGSize(width: cardWidth, height: Self.hudHeight)

        let screen = Self.activeScreen()
        let visible = screen.visibleFrame
        // Horizontally centered, slightly below vertical center (~34% from bottom)
        let cardOrigin = CGPoint(
            x: floor(visible.midX - cardSize.width * 0.5),
            y: floor(visible.minY + visible.height * 0.34 - cardSize.height * 0.5)
        )
        let cardRect = CGRect(origin: cardOrigin, size: cardSize)
        let windowRect = cardRect.insetBy(dx: -Self.bleedInset, dy: -Self.bleedInset)

        setFrame(windowRect, display: true)
        hostView.frame = NSRect(origin: .zero, size: windowRect.size)
        cardView.frame = NSRect(x: Self.bleedInset, y: Self.bleedInset, width: cardSize.width, height: cardSize.height)
        glassSurface.frame = cardView.bounds
        glassSurface.layoutSubtreeIfNeeded()

        let h = cardSize.height
        iconView.frame = NSRect(x: 13, y: floor((h - 20) * 0.5), width: 20, height: 20)
        label.frame = NSRect(x: 41, y: floor((h - 17) * 0.5), width: cardSize.width - 56, height: 17)

        orderFrontRegardless()
        animateIn()

        let item = DispatchWorkItem { [weak self] in
            guard let self, self.animationToken == token else { return }
            self.animateOut(token: token)
        }
        dismissWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.holdDuration, execute: item)
    }

    private func animateIn() {
        guard let layer = cardView.layer else { return }
        ensureCenteredAnchorPoint(on: layer)

        let startTransform = CATransform3DConcat(
            CATransform3DMakeScale(0.94, 0.94, 1.0),
            CATransform3DMakeTranslation(0, -8, 0)
        )

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.removeAllAnimations()
        layer.opacity = 1.0
        layer.transform = CATransform3DIdentity
        CATransaction.commit()

        let spring = CASpringAnimation(keyPath: "transform")
        spring.fromValue = NSValue(caTransform3D: startTransform)
        spring.toValue = NSValue(caTransform3D: CATransform3DIdentity)
        spring.mass = 1.0
        spring.stiffness = 340
        spring.damping = 28
        spring.duration = spring.settlingDuration

        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 0.0
        fade.toValue = 1.0
        fade.duration = 0.16
        fade.timingFunction = CAMediaTimingFunction(name: .easeOut)

        layer.add(spring, forKey: "hudInTransform")
        layer.add(fade, forKey: "hudInOpacity")
    }

    private func animateOut(token: UInt64) {
        guard let layer = cardView.layer else {
            orderOut(nil)
            return
        }
        ensureCenteredAnchorPoint(on: layer)

        let endTransform = CATransform3DConcat(
            CATransform3DMakeScale(0.96, 0.96, 1.0),
            CATransform3DMakeTranslation(0, -6, 0)
        )

        CATransaction.begin()
        CATransaction.setAnimationDuration(0.22)
        CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(name: .easeIn))
        CATransaction.setCompletionBlock { [weak self] in
            Task { @MainActor in
                guard let self, self.animationToken == token else { return }
                self.orderOut(nil)
            }
        }
        layer.opacity = 0.0
        layer.transform = endTransform
        CATransaction.commit()
    }

    private func ensureCenteredAnchorPoint(on layer: CALayer) {
        guard layer.anchorPoint != CGPoint(x: 0.5, y: 0.5) else { return }
        let frame = layer.frame
        layer.anchorPoint = CGPoint(x: 0.5, y: 0.5)
        layer.position = CGPoint(x: frame.midX, y: frame.midY)
    }

    private static func activeScreen() -> NSScreen {
        let mouse = NSEvent.mouseLocation
        if let matched = NSScreen.screens.first(where: { $0.frame.contains(mouse) }) {
            return matched
        }
        return NSScreen.main ?? NSScreen.screens[0]
    }
}
