import AppKit

public enum CascadeMetrics {
    // Panel layout
    public static let panelCornerRadius: CGFloat = 12
    public static let panelInnerPadding: CGFloat = 6
    public static let panelHorizontalGap: CGFloat = 6
    public static let panelBorderWidth: CGFloat = 0.75
    public static let animationBleedInset: CGFloat = 14

    public static let folderPanelMinWidth: CGFloat = 190
    public static let folderPanelMaxWidth: CGFloat = 220
    public static let filePanelMinWidth: CGFloat = 250
    public static let filePanelMaxWidth: CGFloat = 280
    public static let maxHeightScreenRatio: CGFloat = 0.6

    // Row layout (concentric: 12 - 6 = 6pt)
    public static let rowHeight: CGFloat = 28
    public static let rowCornerRadius: CGFloat = 6
    public static let rowHorizontalPadding: CGFloat = 8
    public static let rowElementGap: CGFloat = 7
    public static let iconSize: CGFloat = 16

    // Pooling
    public static let maxPooledPanels: Int = 6

    // Spring-loading & debounce timings
    public static let rootHoverDelay: TimeInterval = 0.24
    public static let subfolderHoverDelay: TimeInterval = 0.18
    public static let axDebounceDelay: TimeInterval = 0.10
    public static let safeTriangleMaxDeferral: TimeInterval = 0.30

    // Core Animation timings & spring constants
    public static let appearMass: CGFloat = 1.0
    public static let appearStiffness: CGFloat = 320
    public static let appearDamping: CGFloat = 28
    public static let appearOffset: CGFloat = 10
    public static let appearScale: CGFloat = 0.96

    public static let hoverTransitionDuration: CFTimeInterval = 0.10

    public static let slotSpringMass: CGFloat = 1.0
    public static let slotSpringStiffness: CGFloat = 320
    public static let slotSpringDamping: CGFloat = 28

    public static let suctionDuration: CFTimeInterval = 0.16
    public static let confirmCrossfadeDuration: CFTimeInterval = 0.14
    public static let confirmHoldDuration: TimeInterval = 0.55

    public static let dismissStaggerInterval: TimeInterval = 0.065
    public static let dismissDuration: CFTimeInterval = 0.18
    public static let dismissScale: CGFloat = 0.97
    public static let dismissSlideOffset: CGFloat = 6

    // Typography & Colors
    public static let titleFont = NSFont.systemFont(ofSize: 13, weight: .regular)
    public static let dateFont = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .regular)
    public static let emptyFont = NSFont.systemFont(ofSize: 12, weight: .regular)

    public static let panelDarkTint = NSColor(white: 0.12, alpha: 0.42)
    public static let panelSpecularBorder = NSColor(white: 1.0, alpha: 0.16)
    public static let ancestorHighlightColor = NSColor(white: 1.0, alpha: 0.15)
    public static let normalTitleColor = NSColor(white: 1.0, alpha: 0.92)
    public static let activeTitleColor = NSColor(white: 1.0, alpha: 1.0)
    public static let normalDateColor = NSColor(white: 1.0, alpha: 0.48)
    public static let activeDateColor = NSColor(white: 1.0, alpha: 0.85)
    public static let normalChevronColor = NSColor(white: 1.0, alpha: 0.45)
    public static let activeChevronColor = NSColor(white: 1.0, alpha: 0.95)
}

public final class FlippedView: NSView {
    public override var isFlipped: Bool { true }
}
