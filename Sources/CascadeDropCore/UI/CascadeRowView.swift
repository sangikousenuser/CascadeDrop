import AppKit
import QuartzCore

public enum CascadeRowVisualState: Equatable {
    case normal
    case active
    case ancestorPath
}

@MainActor
public final class CascadeRowView: NSView {
    public override var isFlipped: Bool { true }

    public private(set) var node: FileNode?
    public private(set) var visualState: CascadeRowVisualState = .normal

    private let iconView = NSImageView()
    private let titleLabel = NSTextField(labelWithString: "")
    private let dateLabel = NSTextField(labelWithString: "")
    private let chevronView = NSImageView()

    private static let chevronImage: NSImage? = {
        let config = NSImage.SymbolConfiguration(pointSize: 10, weight: .semibold)
        let img = NSImage(systemSymbolName: "chevron.right", accessibilityDescription: nil)?
            .withSymbolConfiguration(config)
        img?.isTemplate = true
        return img
    }()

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
        layer?.backgroundColor = NSColor.clear.cgColor

        iconView.imageScaling = .scaleProportionallyDown
        addSubview(iconView)

        titleLabel.font = CascadeMetrics.titleFont
        titleLabel.textColor = CascadeMetrics.normalTitleColor
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.maximumNumberOfLines = 1
        titleLabel.cell?.truncatesLastVisibleLine = true
        titleLabel.isEditable = false
        titleLabel.isBezeled = false
        titleLabel.drawsBackground = false
        addSubview(titleLabel)

        dateLabel.font = CascadeMetrics.dateFont
        dateLabel.textColor = CascadeMetrics.normalDateColor
        dateLabel.alignment = .right
        dateLabel.lineBreakMode = .byClipping
        dateLabel.maximumNumberOfLines = 1
        dateLabel.isEditable = false
        dateLabel.isBezeled = false
        dateLabel.drawsBackground = false
        addSubview(dateLabel)

        chevronView.image = Self.chevronImage
        chevronView.contentTintColor = CascadeMetrics.normalChevronColor
        chevronView.imageScaling = .scaleNone
        addSubview(chevronView)
    }

    public func configure(with node: FileNode, state: CascadeRowVisualState = .normal) {
        self.node = node
        iconView.image = IconCache.shared.rowIcon(for: node)
        titleLabel.stringValue = node.name

        if node.isDirectory {
            chevronView.isHidden = false
            dateLabel.isHidden = true
            dateLabel.stringValue = ""
        } else {
            chevronView.isHidden = true
            dateLabel.isHidden = false
            dateLabel.stringValue = ShortDateFormatter.shared.string(from: node.modificationDate)
        }

        setVisualState(state, animated: false)
        needsLayout = true
    }

    public func setVisualState(_ newState: CascadeRowVisualState, animated: Bool) {
        guard visualState != newState || !animated else { return }
        visualState = newState

        let targetBG: CGColor
        let targetTitleColor: NSColor
        let targetDateColor: NSColor
        let targetChevronColor: NSColor

        switch newState {
        case .normal:
            targetBG = NSColor.clear.cgColor
            targetTitleColor = CascadeMetrics.normalTitleColor
            targetDateColor = CascadeMetrics.normalDateColor
            targetChevronColor = CascadeMetrics.normalChevronColor
        case .active:
            targetBG = NSColor.controlAccentColor.cgColor
            targetTitleColor = CascadeMetrics.activeTitleColor
            targetDateColor = CascadeMetrics.activeDateColor
            targetChevronColor = CascadeMetrics.activeChevronColor
        case .ancestorPath:
            targetBG = CascadeMetrics.ancestorHighlightColor.cgColor
            targetTitleColor = CascadeMetrics.normalTitleColor
            targetDateColor = CascadeMetrics.normalDateColor
            targetChevronColor = NSColor(white: 1.0, alpha: 0.72)
        }

        let applyColors = {
            self.titleLabel.textColor = targetTitleColor
            self.dateLabel.textColor = targetDateColor
            self.chevronView.contentTintColor = targetChevronColor
        }

        if animated {
            CATransaction.begin()
            CATransaction.setAnimationDuration(CascadeMetrics.hoverTransitionDuration)
            CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(name: .easeOut))
            layer?.backgroundColor = targetBG
            CATransaction.commit()

            NSAnimationContext.runAnimationGroup { context in
                context.duration = CascadeMetrics.hoverTransitionDuration
                context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                applyColors()
            }
        } else {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            layer?.backgroundColor = targetBG
            CATransaction.commit()
            applyColors()
        }
    }

    public override func layout() {
        super.layout()
        let h = bounds.height
        let w = bounds.width
        let padX = CascadeMetrics.rowHorizontalPadding
        let gap = CascadeMetrics.rowElementGap
        let iconDim = CascadeMetrics.iconSize

        let iconY = floor((h - iconDim) * 0.5)
        iconView.frame = NSRect(x: padX, y: iconY, width: iconDim, height: iconDim)

        let titleX = padX + iconDim + gap
        var rightEdge = w - padX

        if !chevronView.isHidden {
            let chevronWidth: CGFloat = 10
            let chevronHeight: CGFloat = 12
            chevronView.frame = NSRect(
                x: rightEdge - chevronWidth,
                y: floor((h - chevronHeight) * 0.5),
                width: chevronWidth,
                height: chevronHeight
            )
            rightEdge -= (chevronWidth + gap)
        } else if !dateLabel.isHidden && !dateLabel.stringValue.isEmpty {
            let measured = dateLabel.attributedStringValue.size()
            let dateWidth = ceil(measured.width) + 2
            let dateHeight: CGFloat = 15
            dateLabel.frame = NSRect(
                x: rightEdge - dateWidth,
                y: floor((h - dateHeight) * 0.5),
                width: dateWidth,
                height: dateHeight
            )
            rightEdge -= (dateWidth + gap)
        }

        let titleHeight: CGFloat = 17
        let titleWidth = max(0, rightEdge - titleX)
        titleLabel.frame = NSRect(
            x: titleX,
            y: floor((h - titleHeight) * 0.5),
            width: titleWidth,
            height: titleHeight
        )
    }

    public override func prepareForReuse() {
        super.prepareForReuse()
        node = nil
        iconView.image = nil
        titleLabel.stringValue = ""
        dateLabel.stringValue = ""
        setVisualState(.normal, animated: false)
    }
}
