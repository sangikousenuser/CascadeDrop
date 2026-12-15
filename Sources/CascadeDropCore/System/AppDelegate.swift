import AppKit

@MainActor
public final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var statusItem: NSStatusItem!
    private let menu = NSMenu()
    private let toggleItem = NSMenuItem(title: "CascadeDrop を有効にする", action: #selector(toggleMonitoring), keyEquivalent: "")
    private let accessibilityItem = NSMenuItem(title: "アクセシビリティ権限を確認中...", action: #selector(showOnboardingWindow), keyEquivalent: "")

    private lazy var coordinator = CascadeCoordinator()
    private lazy var dragMonitor = DragMonitor(coordinator: coordinator)
    private var isMonitoringDesired = true
    private var onboardingController: OnboardingWindowController?

    #if DEBUG
    private var sandboxController: SandboxWindowController?
    #endif

    public override init() {
        super.init()
    }

    public func applicationDidFinishLaunching(_ notification: Notification) {
        // Ensure LSUIElement-like accessory behavior even when run via `swift run` without an .app bundle.
        NSApp.setActivationPolicy(.accessory)

        setupStatusBar()
        if FinderAXInspector.isAccessibilityTrusted {
            dragMonitor.start()
        } else {
            showOnboardingWindow()
        }
        updateMenuItems()
    }

    public func applicationWillTerminate(_ notification: Notification) {
        onboardingController?.closeOnboarding()
        dragMonitor.stop()
    }

    // MARK: - Status Bar Menu

    private func setupStatusBar() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem.button {
            let image = NSImage(
                systemSymbolName: "square.stack.3d.down.right",
                accessibilityDescription: "CascadeDrop"
            )
            image?.isTemplate = true
            button.image = image
            button.toolTip = "CascadeDrop"
        }

        menu.delegate = self

        toggleItem.target = self
        menu.addItem(toggleItem)

        accessibilityItem.target = self
        menu.addItem(accessibilityItem)

        #if DEBUG
        menu.addItem(.separator())
        let sandboxItem = NSMenuItem(
            title: "Sandbox を開く (DEBUG)",
            action: #selector(openSandbox),
            keyEquivalent: "d"
        )
        sandboxItem.target = self
        menu.addItem(sandboxItem)
        #endif

        menu.addItem(.separator())
        let quitItem = NSMenuItem(title: "CascadeDrop を終了", action: #selector(quitApp), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)

        statusItem.menu = menu
    }

    public func menuWillOpen(_ menu: NSMenu) {
        updateMenuItems()
    }

    private func updateMenuItems() {
        toggleItem.state = isMonitoringDesired ? .on : .off

        let trusted = FinderAXInspector.isAccessibilityTrusted
        if trusted {
            accessibilityItem.title = "アクセシビリティ権限: 許可済み"
            accessibilityItem.isEnabled = false
        } else {
            accessibilityItem.title = "アクセシビリティ権限: 未許可（初期設定を開く）"
            accessibilityItem.isEnabled = true
        }
    }

    // MARK: - Onboarding / Accessibility Setup

    @objc private func showOnboardingWindow() {
        // Pause drag monitor while onboarding is open so dragging the app card
        // into System Settings never triggers a cascade drag session.
        dragMonitor.stop()

        if onboardingController == nil {
            let controller = OnboardingWindowController()
            controller.onPermissionGranted = { [weak self] in
                self?.updateMenuItems()
            }
            controller.onClose = { [weak self] in
                guard let self else { return }
                self.onboardingController = nil
                if self.isMonitoringDesired {
                    self.dragMonitor.start()
                }
                self.updateMenuItems()
            }
            #if DEBUG
            controller.onOpenSandbox = { [weak self] in
                self?.openSandbox()
            }
            #endif
            onboardingController = controller
        }

        onboardingController?.showOnboarding()
    }

    // MARK: - Actions

    @objc private func toggleMonitoring() {
        isMonitoringDesired.toggle()
        if isMonitoringDesired && onboardingController == nil {
            dragMonitor.start()
        } else {
            dragMonitor.stop()
        }
        updateMenuItems()
    }

    #if DEBUG
    @objc private func openSandbox() {
        if sandboxController == nil {
            sandboxController = SandboxWindowController()
        }
        sandboxController?.showSandbox()
    }
    #endif

    @objc private func quitApp() {
        NSApp.terminate(nil)
    }
}
