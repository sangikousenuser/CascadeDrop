import CoreGraphics

/// Lightweight 2D geometric protection zone (Safe Triangle) used while dragging diagonally
/// from a parent panel row toward an open child panel.
public struct SafeTriangle: Equatable, Sendable {
    public let apex: CGPoint
    public let topCorner: CGPoint
    public let bottomCorner: CGPoint

    public init(apex: CGPoint, topCorner: CGPoint, bottomCorner: CGPoint) {
        self.apex = apex
        self.topCorner = topCorner
        self.bottomCorner = bottomCorner
    }

    /// Builds a triangle from `apex` to the near vertical edge of `childFrame`.
    public static func make(
        from apex: CGPoint,
        to childFrame: CGRect,
        direction: CascadeDirection,
        verticalPadding: CGFloat = 6
    ) -> SafeTriangle {
        let nearX: CGFloat = (direction == .right) ? childFrame.minX : childFrame.maxX
        let top = CGPoint(x: nearX, y: childFrame.maxY + verticalPadding)
        let bottom = CGPoint(x: nearX, y: childFrame.minY - verticalPadding)
        return SafeTriangle(apex: apex, topCorner: top, bottomCorner: bottom)
    }

    /// Returns `true` if `point` lies inside (or on the boundary of) this triangle.
    public func contains(_ point: CGPoint) -> Bool {
        let d1 = cross(point, apex, topCorner)
        let d2 = cross(point, topCorner, bottomCorner)
        let d3 = cross(point, bottomCorner, apex)

        let hasNeg = (d1 < 0) || (d2 < 0) || (d3 < 0)
        let hasPos = (d1 > 0) || (d2 > 0) || (d3 > 0)
        return !(hasNeg && hasPos)
    }

    /// Returns `true` when `currentPoint` is moving toward the child panel along the triangle.
    public static func shouldDeferHoverSwitch(
        previousPoint: CGPoint,
        currentPoint: CGPoint,
        childFrame: CGRect,
        direction: CascadeDirection,
        verticalPadding: CGFloat = 6
    ) -> Bool {
        // Must have some movement toward the child panel on the horizontal axis.
        let dx = currentPoint.x - previousPoint.x
        switch direction {
        case .right:
            guard dx > 0.5 else { return false }
        case .left:
            guard dx < -0.5 else { return false }
        }
        let triangle = make(
            from: previousPoint,
            to: childFrame,
            direction: direction,
            verticalPadding: verticalPadding
        )
        return triangle.contains(currentPoint)
    }

    @inline(__always)
    private func cross(_ p1: CGPoint, _ p2: CGPoint, _ p3: CGPoint) -> CGFloat {
        (p1.x - p3.x) * (p2.y - p3.y) - (p2.x - p3.x) * (p1.y - p3.y)
    }
}
