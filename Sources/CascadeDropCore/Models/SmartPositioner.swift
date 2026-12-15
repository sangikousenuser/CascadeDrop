import CoreGraphics

public enum CascadeDirection: Sendable, Equatable {
    case left
    case right

    public var opposite: CascadeDirection {
        self == .left ? .right : .left
    }
}

public struct PanelPlacement: Equatable, Sendable {
    public let frame: CGRect
    public let direction: CascadeDirection

    public init(frame: CGRect, direction: CascadeDirection) {
        self.frame = frame
        self.direction = direction
    }
}

/// Computes screen-clamped cascade panel frames (AppKit screen coordinates: origin at bottom-left).
public enum SmartPositioner {
    public static let defaultHorizontalGap: CGFloat = 6
    public static let defaultInnerPadding: CGFloat = 6

    /// Determines root panel placement adjacent to a Desktop/Finder folder rect.
    /// If the anchor is near the right edge of the screen, cascades leftward;
    /// if there is insufficient room on the left, expands rightward.
    public static func rootPlacement(
        anchorRect: CGRect,
        panelSize: CGSize,
        visibleFrame: CGRect,
        gap: CGFloat = defaultHorizontalGap,
        innerPadding: CGFloat = defaultInnerPadding
    ) -> PanelPlacement {
        let spaceRight = visibleFrame.maxX - (anchorRect.maxX + gap)
        let spaceLeft = (anchorRect.minX - gap) - visibleFrame.minX

        let nearRightEdge = spaceRight < panelSize.width || anchorRect.midX >= visibleFrame.minX + visibleFrame.width * 0.55

        let chosenDirection: CascadeDirection
        if nearRightEdge {
            if spaceLeft >= panelSize.width {
                chosenDirection = .left
            } else if spaceRight >= panelSize.width {
                chosenDirection = .right
            } else {
                chosenDirection = spaceLeft >= spaceRight ? .left : .right
            }
        } else {
            if spaceRight >= panelSize.width {
                chosenDirection = .right
            } else if spaceLeft >= panelSize.width {
                chosenDirection = .left
            } else {
                chosenDirection = spaceRight >= spaceLeft ? .right : .left
            }
        }

        let rawX: CGFloat = (chosenDirection == .right)
            ? anchorRect.maxX + gap
            : anchorRect.minX - gap - panelSize.width

        // Align top row of root panel with top of anchor rect.
        let rawY = (anchorRect.maxY + innerPadding) - panelSize.height

        let clampedFrame = clamp(
            rect: CGRect(x: rawX, y: rawY, width: panelSize.width, height: panelSize.height),
            to: visibleFrame
        )
        return PanelPlacement(frame: clampedFrame, direction: chosenDirection)
    }

    /// Determines child panel placement aligned horizontally with `parentRowRect` in screen coordinates.
    public static func childPlacement(
        parentPanelFrame: CGRect,
        parentRowRect: CGRect,
        panelSize: CGSize,
        preferredDirection: CascadeDirection,
        visibleFrame: CGRect,
        gap: CGFloat = defaultHorizontalGap,
        innerPadding: CGFloat = defaultInnerPadding
    ) -> PanelPlacement {
        let spaceRight = visibleFrame.maxX - (parentPanelFrame.maxX + gap)
        let spaceLeft = (parentPanelFrame.minX - gap) - visibleFrame.minX

        let chosenDirection: CascadeDirection
        switch preferredDirection {
        case .left:
            if spaceLeft >= panelSize.width {
                chosenDirection = .left
            } else if spaceRight >= panelSize.width {
                chosenDirection = .right
            } else {
                chosenDirection = spaceLeft >= spaceRight ? .left : .right
            }
        case .right:
            if spaceRight >= panelSize.width {
                chosenDirection = .right
            } else if spaceLeft >= panelSize.width {
                chosenDirection = .left
            } else {
                chosenDirection = spaceRight >= spaceLeft ? .right : .left
            }
        }

        let rawX: CGFloat = (chosenDirection == .right)
            ? parentPanelFrame.maxX + gap
            : parentPanelFrame.minX - gap - panelSize.width

        // First row inside child panel starts `innerPadding` below childPanel.maxY.
        let rawY = (parentRowRect.maxY + innerPadding) - panelSize.height

        let clampedFrame = clamp(
            rect: CGRect(x: rawX, y: rawY, width: panelSize.width, height: panelSize.height),
            to: visibleFrame
        )
        return PanelPlacement(frame: clampedFrame, direction: chosenDirection)
    }

    public static func clamp(rect: CGRect, to visibleFrame: CGRect) -> CGRect {
        let width = min(rect.width, visibleFrame.width)
        let height = min(rect.height, visibleFrame.height)

        let minX = visibleFrame.minX
        let maxX = visibleFrame.maxX - width
        let clampedX = min(max(rect.origin.x, minX), maxX)

        let minY = visibleFrame.minY
        let maxY = visibleFrame.maxY - height
        let clampedY = min(max(rect.origin.y, minY), maxY)

        return CGRect(x: clampedX, y: clampedY, width: width, height: height)
    }
}
