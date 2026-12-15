import AppKit

/// Completely event-driven drag monitor (0.0% idle CPU, zero polling timers).
///
/// While idle, only a passive `.leftMouseDragged` global monitor is installed.
/// It checks `NSPasteboard(name: .drag).changeCount` and only enters the active drag state
/// when `changeCount` advances AND file URLs are present on the drag pasteboard.
/// Active monitors (`.leftMouseUp`, Escape `.keyDown`) and AX debouncing are torn down immediately
/// upon mouse release or cancellation.
@MainActor
public final class DragMonitor {
    private let coordinator: CascadeCoordinator
    private let axInspector: FinderAXInspector

    private var idleDragMonitor: Any?
    private var activeMouseUpMonitor: Any?
    private var activeGlobalKeyMonitor: Any?
    private var activeLocalKeyMonitor: Any?

    private var lastDragChangeCount: Int
    private var isMonitoringEnabled = false
    private var isActiveDrag = false
    private var lastExternalRootTarget: RootFolderTarget?

    public var isEnabled: Bool { isMonitoringEnabled }

    public init(coordinator: CascadeCoordinator, axInspector: FinderAXInspector? = nil) {
        self.coordinator = coordinator
        self.axInspector = axInspector ?? FinderAXInspector()
        self.lastDragChangeCount = NSPasteboard(name: .drag).changeCount
    }

    public func start() {
        guard !isMonitoringEnabled else { return }
        isMonitoringEnabled = true
        lastDragChangeCount = NSPasteboard(name: .drag).changeCount

        idleDragMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDragged]) { [weak self] _ in
            Task { @MainActor in
                self?.handleLeftMouseDragged()
            }
        }
    }

    public func stop() {
        guard isMonitoringEnabled else { return }
        isMonitoringEnabled = false

        if let idleDragMonitor {
            NSEvent.removeMonitor(idleDragMonitor)
            self.idleDragMonitor = nil
        }
        endActiveDrag(cancelCoordinator: true)
    }

    // MARK: - Event Handling

    private func handleLeftMouseDragged() {
        guard isMonitoringEnabled else { return }
        let mouseLocation = NSEvent.mouseLocation

        if !isActiveDrag {
            let dragPB = NSPasteboard(name: .drag)
            let currentChangeCount = dragPB.changeCount
            guard currentChangeCount != lastDragChangeCount else {
                return
            }
            lastDragChangeCount = currentChangeCount

            let urls = (dragPB.readObjects(
                forClasses: [NSURL.self],
                options: [.urlReadingFileURLsOnly: true]
            ) as? [URL]) ?? []

            guard !urls.isEmpty else { return }
            enterActiveDrag(urls: urls, at: mouseLocation)
        }

        // Update coordinator immediately for smooth panel hover / Safe Triangle / badge tracking
        coordinator.updateHover(at: mouseLocation, externalRootTarget: lastExternalRootTarget)

        // Schedule debounced (~100ms) Finder AX inspection only when cursor slows/settles
        axInspector.scheduleInspection(at: mouseLocation) { [weak self] resolvedTarget in
            guard let self, self.isActiveDrag else { return }
            self.lastExternalRootTarget = resolvedTarget
            self.coordinator.updateHover(at: NSEvent.mouseLocation, externalRootTarget: resolvedTarget)
        }
    }

    private func enterActiveDrag(urls: [URL], at mouseLocation: CGPoint) {
        isActiveDrag = true
        lastExternalRootTarget = nil
        coordinator.beginDragSession(draggedURLs: urls, cursorLocation: mouseLocation)

        activeMouseUpMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseUp]) { [weak self] _ in
            Task { @MainActor in
                self?.handleLeftMouseUp()
            }
        }

        activeGlobalKeyMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.keyDown]) { [weak self] event in
            if event.keyCode == 53 { // Escape
                Task { @MainActor in
                    self?.endActiveDrag(cancelCoordinator: true)
                }
            }
        }

        activeLocalKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown]) { [weak self] event in
            if event.keyCode == 53 { // Escape
                Task { @MainActor in
                    self?.endActiveDrag(cancelCoordinator: true)
                }
                return nil
            }
            return event
        }
    }

    private func handleLeftMouseUp() {
        guard isActiveDrag else { return }
        let dropPoint = NSEvent.mouseLocation
        teardownActiveSessionMonitors()
        // If CascadePanel's NSDraggingDestination already handled performDragOperation,
        // coordinator.completeDrop becomes a harmless no-op.
        coordinator.completeDrop(at: dropPoint)
    }

    private func endActiveDrag(cancelCoordinator: Bool) {
        teardownActiveSessionMonitors()
        if cancelCoordinator {
            coordinator.cancelSession()
        }
    }

    private func teardownActiveSessionMonitors() {
        isActiveDrag = false
        lastExternalRootTarget = nil
        axInspector.cancelPendingInspection()

        if let activeMouseUpMonitor {
            NSEvent.removeMonitor(activeMouseUpMonitor)
            self.activeMouseUpMonitor = nil
        }
        if let activeGlobalKeyMonitor {
            NSEvent.removeMonitor(activeGlobalKeyMonitor)
            self.activeGlobalKeyMonitor = nil
        }
        if let activeLocalKeyMonitor {
            NSEvent.removeMonitor(activeLocalKeyMonitor)
            self.activeLocalKeyMonitor = nil
        }
    }
}
