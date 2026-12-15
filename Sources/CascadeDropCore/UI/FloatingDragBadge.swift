import AppKit
import QuartzCore

/// Lightweight cursor-following mini file icon (`~22x28pt`) shown while dragging over panels,
/// plus GPU-composited 120Hz suction landing animation into the drop slot.
@MainActor
public final class FloatingDragBadge: NSPanel {
    public override var canBecomeKey: Bool { false }
    public override var canBecomeMain: Bool { false }

    private static let badgeSize = NSSize(width: 26, height: 30)
    private static let cursorOffset = CGPoint(x: 14, y: -32)

    private let hostView = NSView()
    private let badgeContainer = NSView()
    private let iconView = NSImageView()
    private let countBadge = NSTextField(labelWithString: "")

    private var isBadgeVisible = false
    private var isAnimatingSuction = false
    private var lastBadgeScreenOrigin: CGPoint = .zero

    public init() {
        super.init(
            contentRect: NSRect(origin: .zero, size: Self.badgeSize),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: true
        )
        isOpaque = false
        backgroundColor = .clear
        level = NSWindow.Level(rawValue: NSWindow.Level.popUpMenu.rawValue + 2)
        hasShadow = false
        ignoresMouseEvents = true
        hidesOnDeactivate = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        animationBehavior = .none
        isReleasedWhenClosed = false

        hostView.wantsLayer = true
        contentView = hostView

        badgeContainer.frame = NSRect(origin: .zero, size: Self.badgeSize)
        badgeContainer.wantsLayer = true
        badgeContainer.layer?.shadowColor = NSColor.black.cgColor
        badgeContainer.layer?.shadowOpacity = 0.45
        badgeContainer.layer?.shadowRadius = 4
        badgeContainer.layer?.shadowOffset = CGSize(width: 0, height: -2)
        hostView.addSubview(badgeContainer)

        iconView.frame = NSRect(x: 1, y: 2, width: 24, height: 26)
        iconView.imageScaling = .scaleProportionallyDown
        badgeContainer.addSubview(iconView)

        countBadge.font = NSFont.monospacedDigitSystemFont(ofSize: 9, weight: .bold)
        countBadge.textColor = .white
        countBadge.alignment = .center
        countBadge.wantsLayer = true
        countBadge.layer?.backgroundColor = NSColor.controlAccentColor.cgColor
        countBadge.layer?.cornerRadius = 6
        countBadge.layer?.masksToBounds = true
        countBadge.isHidden = true
        badgeContainer.addSubview(countBadge)
    }

    public func configure(icon: NSImage, itemCount: Int) {
        iconView.image = icon
        if itemCount > 1 {
            countBadge.stringValue = "\(itemCount)"
            let w = max(14, ceil(countBadge.attributedStringValue.size().width) + 6)
            countBadge.frame = NSRect(x: Self.badgeSize.width - w, y: Self.badgeSize.height - 13, width: w, height: 12)
            countBadge.isHidden = false
        } else {
            countBadge.isHidden = true
        }
    }

    public func updatePosition(cursorScreenPoint: CGPoint, visible: Bool) {
        guard !isAnimatingSuction else { return }

        if !visible {
            if isBadgeVisible {
                isBadgeVisible = false
                orderOut(nil)
            }
            return
        }

        let origin = CGPoint(
            x: floor(cursorScreenPoint.x + Self.cursorOffset.x),
            y: floor(cursorScreenPoint.y + Self.cursorOffset.y)
        )
        lastBadgeScreenOrigin = origin

        let targetFrame = NSRect(origin: origin, size: Self.badgeSize)
        if !isBadgeVisible {
            isBadgeVisible = true
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            badgeContainer.layer?.removeAllAnimations()
            badgeContainer.layer?.transform = CATransform3DIdentity
            badgeContainer.layer?.opacity = 1.0
            badgeContainer.frame = NSRect(origin: .zero, size: Self.badgeSize)
            CATransaction.commit()

            setFrame(targetFrame, display: true)
            hostView.frame = NSRect(origin: .zero, size: Self.badgeSize)
            orderFrontRegardless()
        } else {
            setFrameOrigin(origin)
        }
    }

    /// Runs a GPU-composited 0.16s spring flight from the badge's current screen position
    /// to the drop slot's 16x16 left icon rect.
    public func animateSuction(
        from cursorScreenPoint: CGPoint,
        to targetIconScreenRect: CGRect,
        completion: @escaping @MainActor () -> Void
    ) {
        isAnimatingSuction = true
        countBadge.isHidden = true

        let startOrigin: CGPoint = isBadgeVisible
            ? lastBadgeScreenOrigin
            : CGPoint(
                x: floor(cursorScreenPoint.x + Self.cursorOffset.x),
                y: floor(cursorScreenPoint.y + Self.cursorOffset.y)
            )
        let startRect = CGRect(origin: startOrigin, size: Self.badgeSize)
        let unionRect = startRect.union(targetIconScreenRect).insetBy(dx: -24, dy: -24)

        setFrame(unionRect, display: true)
        hostView.frame = NSRect(origin: .zero, size: unionRect.size)

        let localStartCenter = CGPoint(
            x: startRect.midX - unionRect.minX,
            y: startRect.midY - unionRect.minY
        )
        let localEndCenter = CGPoint(
            x: targetIconScreenRect.midX - unionRect.minX,
            y: targetIconScreenRect.midY - unionRect.minY
        )

        badgeContainer.frame = NSRect(
            x: localStartCenter.x - Self.badgeSize.width * 0.5,
            y: localStartCenter.y - Self.badgeSize.height * 0.5,
            width: Self.badgeSize.width,
            height: Self.badgeSize.height
        )

        orderFrontRegardless()
        isBadgeVisible = true

        guard let layer = badgeContainer.layer else {
            finishSuction(completion: completion)
            return
        }

        layer.anchorPoint = CGPoint(x: 0.5, y: 0.5)
        layer.position = localStartCenter

        let scaleRatio: CGFloat = CascadeMetrics.iconSize / 24.0
        let endTransform = CATransform3DMakeScale(scaleRatio, scaleRatio, 1.0)

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.removeAllAnimations()
        layer.position = localEndCenter
        layer.transform = endTransform
        CATransaction.commit()

        let posSpring = CASpringAnimation(keyPath: "position")
        posSpring.fromValue = NSValue(point: localStartCenter)
        posSpring.toValue = NSValue(point: localEndCenter)
        posSpring.mass = 1.0
        posSpring.stiffness = 560
        posSpring.damping = 34
        posSpring.duration = CascadeMetrics.suctionDuration

        let scaleSpring = CASpringAnimation(keyPath: "transform")
        scaleSpring.fromValue = NSValue(caTransform3D: CATransform3DIdentity)
        scaleSpring.toValue = NSValue(caTransform3D: endTransform)
        scaleSpring.mass = 1.0
        scaleSpring.stiffness = 560
        scaleSpring.damping = 34
        scaleSpring.duration = CascadeMetrics.suctionDuration

        layer.add(posSpring, forKey: "suctionPosition")
        layer.add(scaleSpring, forKey: "suctionScale")

        DispatchQueue.main.asyncAfter(deadline: .now() + CascadeMetrics.suctionDuration) { [weak self] in
            self?.finishSuction(completion: completion)
        }
    }

    private func finishSuction(completion: @escaping @MainActor () -> Void) {
        isAnimatingSuction = false
        hideImmediately()
        completion()
    }

    public func hideImmediately() {
        isAnimatingSuction = false
        isBadgeVisible = false
        badgeContainer.layer?.removeAllAnimations()
        orderOut(nil)
    }
}
