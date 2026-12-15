import AppKit
import QuartzCore

public enum DropSlotVisualState: Equatable {
    case hidden
    case ready
    case confirmed
    case settled
}

@MainActor
public final class DropSlotView: NSView {
    public override var isFlipped: Bool { true }

    public private(set) var state: DropSlotVisualState = .hidden

    private let contentContainer = FlippedView()
    private let iconView = NSImageView()
    private let titleLabel = NSTextField(labelWithString: "")
    private let nowLabel = NSTextField(labelWithString: L10n.string("slot.now"))

    public override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setupView()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        setupView()
    }

    private func setupView() {
        wantsLayer = true
        layer?.cornerRadius = CascadeMetrics.rowCornerRadius
        layer?.cornerCurve = .continuous
        layer?.opacity = 0
        layer?.backgroundColor = NSColor.clear.cgColor
        layer?.borderWidth = 0
        layer?.borderColor = NSColor.clear.cgColor

        contentContainer.wantsLayer = true
        contentContainer.layer?.opacity = 0
        addSubview(contentContainer)

        iconView.imageScaling = .scaleProportionallyDown
        contentContainer.addSubview(iconView)

        titleLabel.font = CascadeMetrics.titleFont
        titleLabel.textColor = CascadeMetrics.activeTitleColor
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.maximumNumberOfLines = 1
        titleLabel.cell?.truncatesLastVisibleLine = true
        titleLabel.isEditable = false
        titleLabel.isBezeled = false
        titleLabel.drawsBackground = false
        contentContainer.addSubview(titleLabel)

        nowLabel.font = CascadeMetrics.dateFont
        nowLabel.textColor = CascadeMetrics.activeDateColor
        nowLabel.alignment = .right
        nowLabel.maximumNumberOfLines = 1
        nowLabel.isEditable = false
        nowLabel.isBezeled = false
        nowLabel.drawsBackground = false
        contentContainer.addSubview(nowLabel)
    }

    public override func layout() {
        super.layout()
        contentContainer.frame = bounds

        let h = bounds.height
        let w = bounds.width
        let padX = CascadeMetrics.rowHorizontalPadding
        let gap = CascadeMetrics.rowElementGap
        let iconDim = CascadeMetrics.iconSize

        iconView.frame = NSRect(
            x: padX,
            y: floor((h - iconDim) * 0.5),
            width: iconDim,
            height: iconDim
        )

        let nowMeasured = nowLabel.attributedStringValue.size()
        let nowWidth = ceil(nowMeasured.width) + 2
        let nowHeight: CGFloat = 15
        let rightEdge = w - padX
        nowLabel.frame = NSRect(
            x: rightEdge - nowWidth,
            y: floor((h - nowHeight) * 0.5),
            width: nowWidth,
            height: nowHeight
        )

        let titleX = padX + iconDim + gap
        let titleWidth = max(0, (rightEdge - nowWidth - gap) - titleX)
        let titleHeight: CGFloat = 17
        titleLabel.frame = NSRect(
            x: titleX,
            y: floor((h - titleHeight) * 0.5),
            width: titleWidth,
            height: titleHeight
        )
    }

    /// Returns the left 16x16 icon frame in screen coordinates for the suction landing target.
    public func iconFrameInScreen() -> CGRect? {
        guard let window else { return nil }
        layoutSubtreeIfNeeded()
        let iconInWindow = iconView.convert(iconView.bounds, to: nil)
        return window.convertToScreen(iconInWindow)
    }

    public func setReady(animated: Bool) {
        state = .ready
        let accent = NSColor.controlAccentColor

        if animated {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            layer?.backgroundColor = accent.withAlphaComponent(0.08).cgColor
            layer?.borderWidth = 1.5
            layer?.borderColor = accent.cgColor
            contentContainer.layer?.opacity = 0
            CATransaction.commit()

            let opacityAnim = CABasicAnimation(keyPath: "opacity")
            opacityAnim.fromValue = layer?.presentation()?.opacity ?? 0
            opacityAnim.toValue = 1.0
            opacityAnim.duration = 0.16
            opacityAnim.timingFunction = CAMediaTimingFunction(name: .easeOut)
            layer?.opacity = 1.0
            layer?.add(opacityAnim, forKey: "slotOpacity")

            let scaleAnim = CASpringAnimation(keyPath: "transform.scale.y")
            scaleAnim.fromValue = 0.72
            scaleAnim.toValue = 1.0
            scaleAnim.mass = CascadeMetrics.slotSpringMass
            scaleAnim.stiffness = CascadeMetrics.slotSpringStiffness
            scaleAnim.damping = CascadeMetrics.slotSpringDamping
            scaleAnim.duration = scaleAnim.settlingDuration
            layer?.transform = CATransform3DIdentity
            layer?.add(scaleAnim, forKey: "slotScaleY")
        } else {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            layer?.backgroundColor = accent.withAlphaComponent(0.08).cgColor
            layer?.borderWidth = 1.5
            layer?.borderColor = accent.cgColor
            layer?.opacity = 1.0
            layer?.transform = CATransform3DIdentity
            contentContainer.layer?.opacity = 0
            CATransaction.commit()
        }
    }

    public func setHidden(animated: Bool) {
        state = .hidden
        if animated {
            CATransaction.begin()
            CATransaction.setAnimationDuration(0.14)
            CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(name: .easeOut))
            layer?.opacity = 0
            contentContainer.layer?.opacity = 0
            CATransaction.commit()
        } else {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            layer?.removeAllAnimations()
            layer?.opacity = 0
            layer?.backgroundColor = NSColor.clear.cgColor
            layer?.borderWidth = 0
            contentContainer.layer?.opacity = 0
            CATransaction.commit()
        }
    }

    /// Crossfades from outline slot into solid accent blue + file icon + filename + "Now" in 0.14s.
    public func showConfirmation(icon: NSImage, title: String, animated: Bool = true) {
        state = .confirmed
        iconView.image = icon
        titleLabel.stringValue = title
        titleLabel.textColor = CascadeMetrics.activeTitleColor
        nowLabel.textColor = CascadeMetrics.activeDateColor
        needsLayout = true
        layoutSubtreeIfNeeded()

        let accent = NSColor.controlAccentColor
        if animated {
            CATransaction.begin()
            CATransaction.setAnimationDuration(CascadeMetrics.confirmCrossfadeDuration)
            CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(name: .easeOut))
            layer?.opacity = 1.0
            layer?.backgroundColor = accent.cgColor
            layer?.borderWidth = 0
            layer?.borderColor = NSColor.clear.cgColor
            contentContainer.layer?.opacity = 1.0
            CATransaction.commit()
        } else {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            layer?.opacity = 1.0
            layer?.backgroundColor = accent.cgColor
            layer?.borderWidth = 0
            layer?.borderColor = NSColor.clear.cgColor
            contentContainer.layer?.opacity = 1.0
            CATransaction.commit()
        }
    }

    /// Fades confirmation accent highlight back to normal row appearance prior to dismissal.
    public func transitionToSettledRow(animated: Bool = true) {
        guard state == .confirmed else { return }
        state = .settled
        if animated {
            CATransaction.begin()
            CATransaction.setAnimationDuration(0.14)
            CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(name: .easeOut))
            layer?.backgroundColor = NSColor.clear.cgColor
            CATransaction.commit()

            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.14
                context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                self.titleLabel.textColor = CascadeMetrics.normalTitleColor
                self.nowLabel.textColor = CascadeMetrics.normalDateColor
            }
        } else {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            layer?.backgroundColor = NSColor.clear.cgColor
            CATransaction.commit()
            titleLabel.textColor = CascadeMetrics.normalTitleColor
            nowLabel.textColor = CascadeMetrics.normalDateColor
        }
    }

    public func resetForReuse() {
        iconView.image = nil
        titleLabel.stringValue = ""
        setHidden(animated: false)
    }
}
