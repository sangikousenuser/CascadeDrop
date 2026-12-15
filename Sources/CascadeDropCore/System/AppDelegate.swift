import AppKit

@MainActor
public final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var statusItem: NSStatusItem!
    private let menu = NSMenu()
    private let toggleItem = NSMenuItem(title: L10n.string("menu.enable"), action: #selector(toggleMonitoring), keyEquivalent: "")
    private let accessibilityItem = NSMenuItem(title: "", action: #selector(openAccessibilityOnboarding), keyEquivalent: "")
    private let fullDiskAccessItem = NSMenuItem(title: "", action: #selector(openFullDiskAccessOnboarding), keyEquivalent: "")
    private let updateItem = NSMenuItem(title: L10n.string("menu.checkUpdates"), action: #selector(checkForUpdates), keyEquivalent: "")

    private lazy var coordinator = CascadeCoordinator()
    private lazy var dragMonitor = DragMonitor(coordinator: coordinator)
    private let releaseUpdater = ReleaseUpdater()
    private var isMonitoringDesired = true
    private var onboardingController: OnboardingWindowController?
    private var welcomeController: WelcomeTutorialWindowController?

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
        releaseUpdater.onAvailableReleaseChanged = { [weak self] _ in
            self?.updateMenuItems()
        }

        let justUpdated = ReleaseUpdater.consumeJustUpdatedFlag()
        if FinderAXInspector.hasAllRecommendedPermissions {
            dragMonitor.start()
            if !justUpdated && OnboardingState.consumePendingWelcomeAfterSetup() {
                showWelcomeTutorial()
            } else {
                OnboardingState.clearPendingWelcome()
                releaseUpdater.checkOnLaunchIfDue()
            }
        } else if justUpdated && FinderAXInspector.isAccessibilityTrusted {
            // Post-update launch where Accessibility persisted: start silently without re-opening onboarding.
            OnboardingState.clearPendingWelcome()
            dragMonitor.start()
        } else {
            showOnboardingWindow(startingAt: nil)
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

        fullDiskAccessItem.target = self
        menu.addItem(fullDiskAccessItem)

        let tutorialItem = NSMenuItem(title: L10n.string("menu.tutorial"), action: #selector(openWelcomeTutorial), keyEquivalent: "")
        tutorialItem.target = self
        menu.addItem(tutorialItem)

        updateItem.target = self
        menu.addItem(updateItem)

        #if DEBUG
        menu.addItem(.separator())
        let sandboxItem = NSMenuItem(
            title: L10n.string("menu.sandbox"),
            action: #selector(openSandbox),
            keyEquivalent: "d"
        )
        sandboxItem.target = self
        menu.addItem(sandboxItem)
        #endif

        menu.addItem(.separator())
        let quitItem = NSMenuItem(title: L10n.string("menu.quit"), action: #selector(quitApp), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)

        statusItem.menu = menu
    }

    public func menuWillOpen(_ menu: NSMenu) {
        updateMenuItems()
    }

    private func updateMenuItems() {
        toggleItem.state = isMonitoringDesired ? .on : .off

        if FinderAXInspector.isAccessibilityTrusted {
            accessibilityItem.title = L10n.string("menu.accessibility.granted")
            accessibilityItem.isEnabled = false
        } else {
            accessibilityItem.title = L10n.string("menu.accessibility.denied")
            accessibilityItem.isEnabled = true
        }

        if FinderAXInspector.hasFullDiskAccess {
            fullDiskAccessItem.title = L10n.string("menu.fullDiskAccess.granted")
            fullDiskAccessItem.isEnabled = false
        } else {
            fullDiskAccessItem.title = L10n.string("menu.fullDiskAccess.denied")
            fullDiskAccessItem.isEnabled = true
        }

        if let release = releaseUpdater.availableRelease {
            updateItem.title = L10n.format("menu.updateAvailable", release.tagName)
        } else {
            updateItem.title = L10n.string("menu.checkUpdates")
        }
    }

    // MARK: - Onboarding / Permissions Setup

    @objc private func openAccessibilityOnboarding() {
        showOnboardingWindow(startingAt: .accessibility)
    }

    @objc private func openFullDiskAccessOnboarding() {
        showOnboardingWindow(startingAt: .fullDiskAccess)
    }

    private func showOnboardingWindow(startingAt step: OnboardingPermissionStep?) {
        // Pause drag monitor while onboarding is open so dragging the app icon
        // into System Settings never triggers a cascade drag session.
        dragMonitor.stop()

        if onboardingController == nil {
            let controller = OnboardingWindowController()
            controller.onPermissionGranted = { [weak self] in
                self?.updateMenuItems()
            }
            controller.onAllPermissionsCompleted = { [weak self] in
                self?.showWelcomeTutorial()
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

        onboardingController?.showOnboarding(startingAt: step)
    }

    // MARK: - Welcome Tutorial

    @objc private func openWelcomeTutorial() {
        showWelcomeTutorial()
    }

    private func showWelcomeTutorial() {
        if welcomeController == nil {
            let controller = WelcomeTutorialWindowController()
            controller.onClose = { [weak self] in
                self?.welcomeController = nil
            }
            welcomeController = controller
        }
        welcomeController?.showWelcome()
    }

    // MARK: - Actions

    @objc private func checkForUpdates() {
        releaseUpdater.promptAvailableUpdateIfPresent()
    }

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
