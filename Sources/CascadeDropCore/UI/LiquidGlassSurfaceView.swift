import AppKit
import QuartzCore

public enum LiquidGlassStyle: Int, Sendable {
    case regular = 0
    case clear = 1
}

/// Pure AppKit glass surface that renders native **macOS 26+ Liquid Glass (`NSGlassEffectView`)**
/// when available at runtime, and seamlessly falls back to dark glassmorphic `NSVisualEffectView`
/// on macOS 14–15.
///
/// Uses runtime class resolution (`NSClassFromString("NSGlassEffectView")`) when built on
/// older SDKs (such as GitHub Actions `macos-15`) AND native `NSGlassEffectView` when built on
/// macOS 26+ SDK, so a single binary works everywhere with zero external dependencies.
@MainActor
public final class LiquidGlassSurfaceView: NSView {
    public let contentContainer: NSView
    public private(set) var isUsingLiquidGlass: Bool = false

    private let cornerRadius: CGFloat
    private let tintColor: NSColor
    private let glassStyle: LiquidGlassStyle
    private let flippedContent: Bool

    private var glassBackingView: NSView?
    private var visualEffectView: NSVisualEffectView?
    private var fallbackTintLayer: CALayer?
    private var fallbackBorderLayer: CALayer?

    public override var isFlipped: Bool { flippedContent }

    public init(
        cornerRadius: CGFloat,
        tintColor: NSColor,
        style: LiquidGlassStyle = .regular,
        flipped: Bool = true
    ) {
        self.cornerRadius = cornerRadius
        self.tintColor = tintColor
        self.glassStyle = style
        self.flippedContent = flipped
        self.contentContainer = flipped ? FlippedView() : NSView()
        super.init(frame: .zero)
        setupSurface()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setupSurface() {
        wantsLayer = true
        appearance = NSAppearance(named: .darkAqua)
        contentContainer.wantsLayer = true

        if configureNativeLiquidGlassIfAvailable() {
            isUsingLiquidGlass = true
            return
        }

        // macOS 14–15 Dark Glassmorphism fallback
        let vev = NSVisualEffectView()
        vev.material = .hudWindow
        vev.blendingMode = .behindWindow
        vev.state = .active
        vev.appearance = NSAppearance(named: .darkAqua)
        vev.wantsLayer = true
        vev.layer?.cornerRadius = cornerRadius
        vev.layer?.cornerCurve = .continuous
        vev.layer?.masksToBounds = true
        addSubview(vev)
        visualEffectView = vev

        let tint = CALayer()
        tint.backgroundColor = tintColor.cgColor
        tint.cornerRadius = cornerRadius
        tint.cornerCurve = .continuous
        vev.layer?.addSublayer(tint)
        fallbackTintLayer = tint

        let border = CALayer()
        border.borderWidth = CascadeMetrics.panelBorderWidth
        border.borderColor = CascadeMetrics.panelSpecularBorder.cgColor
        border.cornerRadius = cornerRadius
        border.cornerCurve = .continuous
        border.backgroundColor = NSColor.clear.cgColor
        vev.layer?.addSublayer(border)
        fallbackBorderLayer = border

        addSubview(contentContainer)
    }

    private func configureNativeLiquidGlassIfAvailable() -> Bool {
        // Subtle dark readability veil inside glass so white text stays crisp even over pure white windows,
        // while preserving full Liquid Glass edge refraction.
        contentContainer.layer?.backgroundColor = NSColor(white: 0.06, alpha: 0.22).cgColor
        contentContainer.layer?.cornerRadius = cornerRadius
        contentContainer.layer?.cornerCurve = .continuous
        contentContainer.layer?.masksToBounds = true

        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            let glass = NSGlassEffectView(frame: .zero)
            glass.appearance = NSAppearance(named: .darkAqua)
            glass.cornerRadius = cornerRadius
            glass.tintColor = tintColor
            glass.style = (glassStyle == .clear) ? .clear : .regular
            glass.contentView = contentContainer
            addSubview(glass)
            glassBackingView = glass
            return true
        }
        return false
        #else
        // Runtime bridge when compiled with macOS 15 SDK (e.g. GitHub Actions macos-15 runner)
        // so the resulting binary still activates native Liquid Glass on macOS 26+!
        let osVersion = ProcessInfo.processInfo.operatingSystemVersion
        guard osVersion.majorVersion >= 26,
              let glassClass = NSClassFromString("NSGlassEffectView") as? NSView.Type else {
            return false
        }
        let glass = glassClass.init(frame: .zero)
        glass.appearance = NSAppearance(named: .darkAqua)
        let setCornerSel = NSSelectorFromString("setCornerRadius:")
        if glass.responds(to: setCornerSel) {
            glass.setValue(NSNumber(value: Double(cornerRadius)), forKey: "cornerRadius")
        }
        let setTintSel = NSSelectorFromString("setTintColor:")
        if glass.responds(to: setTintSel) {
            glass.setValue(tintColor, forKey: "tintColor")
        }
        let setStyleSel = NSSelectorFromString("setStyle:")
        if glass.responds(to: setStyleSel) {
            glass.setValue(NSNumber(value: glassStyle.rawValue), forKey: "style")
        }
        let setContentSel = NSSelectorFromString("setContentView:")
        if glass.responds(to: setContentSel) {
            glass.setValue(contentContainer, forKey: "contentView")
        } else {
            glass.addSubview(contentContainer)
        }
        addSubview(glass)
        glassBackingView = glass
        return true
        #endif
    }

    public override func layout() {
        super.layout()
        if let glassBackingView {
            glassBackingView.frame = bounds
            contentContainer.frame = glassBackingView.bounds
        } else {
            visualEffectView?.frame = bounds
            contentContainer.frame = bounds
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            fallbackTintLayer?.frame = bounds
            fallbackBorderLayer?.frame = bounds
            CATransaction.commit()
        }
    }
}
