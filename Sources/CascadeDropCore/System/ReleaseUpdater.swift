import AppKit
import Foundation

public struct SemVer: Comparable, Equatable, Sendable {
    public let major: Int
    public let minor: Int
    public let patch: Int

    public init?(_ raw: String) {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let stripped = trimmed.hasPrefix("v") || trimmed.hasPrefix("V")
            ? String(trimmed.dropFirst())
            : trimmed
        let core = stripped.split(separator: "-", maxSplits: 1).first.map(String.init) ?? stripped
        let parts = core.split(separator: ".").compactMap { Int($0) }
        guard !parts.isEmpty, parts.count <= 3 else { return nil }
        self.major = parts[0]
        self.minor = parts.count > 1 ? parts[1] : 0
        self.patch = parts.count > 2 ? parts[2] : 0
    }

    public static func < (lhs: SemVer, rhs: SemVer) -> Bool {
        if lhs.major != rhs.major { return lhs.major < rhs.major }
        if lhs.minor != rhs.minor { return lhs.minor < rhs.minor }
        return lhs.patch < rhs.patch
    }
}

public struct GitHubReleaseInfo: Decodable, Equatable, Sendable {
    public struct Asset: Decodable, Equatable, Sendable {
        public let name: String
        public let browserDownloadURL: URL

        enum CodingKeys: String, CodingKey {
            case name
            case browserDownloadURL = "browser_download_url"
        }

        public init(name: String, browserDownloadURL: URL) {
            self.name = name
            self.browserDownloadURL = browserDownloadURL
        }
    }

    public let tagName: String
    public let htmlURL: URL
    public let body: String?
    public let assets: [Asset]

    enum CodingKeys: String, CodingKey {
        case tagName = "tag_name"
        case htmlURL = "html_url"
        case body
        case assets
    }

    public var dmgAsset: Asset? {
        assets.first { $0.name.lowercased().hasSuffix(".dmg") }
    }
}

public enum ReleaseUpdateError: Error, LocalizedError {
    case invalidHTTPStatus(Int)
    case missingDMGAsset
    case mountFailed
    case appBundleNotFoundInDMG
    case notRunningFromAppBundle
    case destinationNotWritable(URL)

    public var errorDescription: String? {
        switch self {
        case .invalidHTTPStatus(let code):
            return "HTTP \(code)"
        case .missingDMGAsset:
            return "No .dmg asset found in release."
        case .mountFailed:
            return "Could not mount downloaded DMG."
        case .appBundleNotFoundInDMG:
            return "CascadeDrop.app not found inside DMG."
        case .notRunningFromAppBundle:
            return "Auto-install requires running from CascadeDrop.app."
        case .destinationNotWritable(let url):
            return "Cannot write to \(url.path)."
        }
    }
}

@MainActor
private final class UpdateProgressWindowController: NSWindowController {
    private let glassSurface = LiquidGlassSurfaceView(
        cornerRadius: 14,
        tintColor: NSColor(white: 0.10, alpha: 0.50),
        style: .regular,
        flipped: true
    )
    private let titleLabel = NSTextField(labelWithString: "")
    private let progressBar = NSProgressIndicator()

    init() {
        let rect = NSRect(x: 0, y: 0, width: 340, height: 96)
        let win = NSWindow(
            contentRect: rect,
            styleMask: [.titled, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        win.titlebarAppearsTransparent = true
        win.titleVisibility = .hidden
        win.appearance = NSAppearance(named: .darkAqua)
        win.isOpaque = false
        win.backgroundColor = .clear
        win.isReleasedWhenClosed = false
        win.center()
        super.init(window: win)

        glassSurface.frame = rect
        win.contentView = glassSurface
        glassSurface.layoutSubtreeIfNeeded()
        let content = glassSurface.contentContainer

        titleLabel.font = NSFont.systemFont(ofSize: 13, weight: .medium)
        titleLabel.textColor = NSColor(white: 1.0, alpha: 0.94)
        titleLabel.frame = NSRect(x: 20, y: 24, width: rect.width - 40, height: 18)
        content.addSubview(titleLabel)

        progressBar.style = .bar
        progressBar.isIndeterminate = true
        progressBar.frame = NSRect(x: 20, y: 54, width: rect.width - 40, height: 18)
        content.addSubview(progressBar)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func show(message: String) {
        titleLabel.stringValue = message
        progressBar.startAnimation(nil)
        window?.center()
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    func update(message: String) {
        titleLabel.stringValue = message
    }

    func dismiss() {
        progressBar.stopAnimation(nil)
        window?.orderOut(nil)
    }
}

/// Zero-dependency, zero-idle-CPU GitHub Releases updater.
/// Checks once on launch (throttled to every 12h) or on manual user click;
/// downloads the latest `.dmg`, verifies `CascadeDrop.app`, swaps it in place, and relaunches.
@MainActor
public final class ReleaseUpdater {
    public nonisolated static let defaultRepo = "sangikousenuser/CascadeDrop"
    private static let lastCheckKey = "CascadeDrop.lastUpdateCheckTimestamp"
    private static let justUpdatedKey = "CascadeDrop.justUpdated"
    private static let throttleInterval: TimeInterval = 12 * 3600

    public private(set) var availableRelease: GitHubReleaseInfo?
    public var onAvailableReleaseChanged: ((GitHubReleaseInfo?) -> Void)?

    private let repo: String
    private var isChecking = false
    private var isInstalling = false
    private var progressController: UpdateProgressWindowController?

    public init(repo: String = ReleaseUpdater.defaultRepo) {
        self.repo = repo
    }

    public static var currentVersionString: String {
        (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "1.0.0"
    }

    public nonisolated static func isNewerRelease(_ release: GitHubReleaseInfo, than currentVersion: String) -> Bool {
        guard let current = SemVer(currentVersion),
              let latest = SemVer(release.tagName) else {
            return false
        }
        return latest > current
    }

    public nonisolated static func parseReleaseJSON(_ data: Data) throws -> GitHubReleaseInfo {
        try JSONDecoder().decode(GitHubReleaseInfo.self, from: data)
    }

    @discardableResult
    public static func consumeJustUpdatedFlag(defaults: UserDefaults = .standard) -> Bool {
        guard defaults.bool(forKey: justUpdatedKey) else { return false }
        defaults.set(false, forKey: justUpdatedKey)
        return true
    }

    /// Parses the leaf signing `Authority=` from `codesign -dvvv` stderr output.
    /// Returns `nil` for ad-hoc / unsigned bundles (`Signature=adhoc`).
    public nonisolated static func parseSigningAuthority(fromCodesignOutput output: String) -> String? {
        for rawLine in output.split(whereSeparator: \.isNewline) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("Authority=") {
                let authority = String(line.dropFirst("Authority=".count)).trimmingCharacters(in: .whitespaces)
                if !authority.isEmpty {
                    return authority
                }
            }
        }
        return nil
    }

    private nonisolated static func signingAuthority(of appURL: URL) -> String? {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/codesign")
        proc.arguments = ["-dvvv", appURL.path]
        let errPipe = Pipe()
        proc.standardError = errPipe
        proc.standardOutput = Pipe()
        do {
            try proc.run()
            proc.waitUntilExit()
            let data = errPipe.fileHandleForReading.readDataToEndOfFile()
            let text = String(data: data, encoding: .utf8) ?? ""
            return parseSigningAuthority(fromCodesignOutput: text)
        } catch {
            return nil
        }
    }

    /// Performs a single throttled check at launch (no recurring timers -> 0.0% idle CPU).
    public func checkOnLaunchIfDue() {
        let now = Date().timeIntervalSince1970
        let last = UserDefaults.standard.double(forKey: Self.lastCheckKey)
        guard now - last >= Self.throttleInterval else { return }

        DispatchQueue.main.asyncAfter(deadline: .now() + 3.0) { [weak self] in
            self?.checkForUpdates(userInitiated: false)
        }
    }

    public func checkForUpdates(userInitiated: Bool) {
        guard !isChecking, !isInstalling else { return }
        guard let url = URL(string: "https://api.github.com/repos/\(repo)/releases/latest") else { return }

        isChecking = true
        var request = URLRequest(url: url)
        request.timeoutInterval = 15
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("CascadeDrop/\(Self.currentVersionString)", forHTTPHeaderField: "User-Agent")

        Task {
            defer { self.isChecking = false }
            do {
                let (data, response) = try await URLSession.shared.data(for: request)
                if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                    throw ReleaseUpdateError.invalidHTTPStatus(http.statusCode)
                }
                let release = try Self.parseReleaseJSON(data)
                UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: Self.lastCheckKey)

                if Self.isNewerRelease(release, than: Self.currentVersionString) {
                    self.availableRelease = release
                    self.onAvailableReleaseChanged?(release)
                    self.presentUpdateAlert(for: release)
                } else {
                    self.availableRelease = nil
                    self.onAvailableReleaseChanged?(nil)
                    if userInitiated {
                        self.presentUpToDateAlert()
                    }
                }
            } catch {
                if userInitiated {
                    self.presentErrorAlert(message: error.localizedDescription)
                }
            }
        }
    }

    public func promptAvailableUpdateIfPresent() {
        if let release = availableRelease {
            presentUpdateAlert(for: release)
        } else {
            checkForUpdates(userInitiated: true)
        }
    }

    // MARK: - Alerts & Installation

    private func presentUpdateAlert(for release: GitHubReleaseInfo) {
        let alert = NSAlert()
        alert.alertStyle = .informational
        alert.messageText = L10n.format("update.available.title", release.tagName)
        alert.informativeText = L10n.format("update.available.message", Self.currentVersionString, release.tagName)
        alert.addButton(withTitle: L10n.string("update.action.install"))
        alert.addButton(withTitle: L10n.string("update.action.releasePage"))
        alert.addButton(withTitle: L10n.string("update.action.later"))

        NSApp.activate(ignoringOtherApps: true)
        let response = alert.runModal()
        switch response {
        case .alertFirstButtonReturn:
            installRelease(release)
        case .alertSecondButtonReturn:
            NSWorkspace.shared.open(release.htmlURL)
        default:
            break
        }
    }

    private func presentUpToDateAlert() {
        let alert = NSAlert()
        alert.alertStyle = .informational
        alert.messageText = L10n.string("update.upToDate.title")
        alert.informativeText = L10n.format("update.upToDate.message", Self.currentVersionString)
        alert.addButton(withTitle: "OK")
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }

    private func presentErrorAlert(message: String) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = L10n.string("update.error.title")
        alert.informativeText = message
        alert.addButton(withTitle: "OK")
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }

    private func installRelease(_ release: GitHubReleaseInfo) {
        guard !isInstalling else { return }
        guard let dmgAsset = release.dmgAsset else {
            NSWorkspace.shared.open(release.htmlURL)
            return
        }

        let currentAppURL = Bundle.main.bundleURL
        guard currentAppURL.pathExtension.lowercased() == "app" else {
            NSWorkspace.shared.open(release.htmlURL)
            return
        }

        let parentDir = currentAppURL.deletingLastPathComponent()
        guard FileManager.default.isWritableFile(atPath: parentDir.path) else {
            NSWorkspace.shared.open(release.htmlURL)
            return
        }

        isInstalling = true
        let progress = UpdateProgressWindowController()
        progressController = progress
        progress.show(message: L10n.format("update.progress.downloading", release.tagName))

        Task {
            do {
                let (downloadedTempURL, response) = try await URLSession.shared.download(from: dmgAsset.browserDownloadURL)
                if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                    throw ReleaseUpdateError.invalidHTTPStatus(http.statusCode)
                }

                progress.update(message: L10n.string("update.progress.installing"))

                let stagedAppURL = try await Self.extractAndStageApp(
                    fromDMG: downloadedTempURL,
                    intoParentDirectory: parentDir,
                    currentAppURL: currentAppURL
                )

                progress.dismiss()
                self.progressController = nil
                self.isInstalling = false

                UserDefaults.standard.set(true, forKey: Self.justUpdatedKey)
                Self.replaceAppAndRelaunch(stagedAppURL: stagedAppURL, targetAppURL: currentAppURL)
            } catch {
                progress.dismiss()
                self.progressController = nil
                self.isInstalling = false
                self.presentErrorAlert(message: error.localizedDescription)
            }
        }
    }

    private nonisolated static func extractAndStageApp(
        fromDMG tempDownloadURL: URL,
        intoParentDirectory parentDir: URL,
        currentAppURL: URL
    ) async throws -> URL {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let fm = FileManager.default
                let workDir = fm.temporaryDirectory.appendingPathComponent("CascadeDropUpdate-\(UUID().uuidString)", isDirectory: true)
                let dmgURL = workDir.appendingPathComponent("update.dmg")
                let mountDir = workDir.appendingPathComponent("mount", isDirectory: true)

                defer {
                    _ = runProcess("/usr/bin/hdiutil", ["detach", mountDir.path, "-quiet", "-force"])
                    try? fm.removeItem(at: workDir)
                }

                do {
                    try fm.createDirectory(at: mountDir, withIntermediateDirectories: true)
                    try fm.moveItem(at: tempDownloadURL, to: dmgURL)

                    let mountStatus = runProcess(
                        "/usr/bin/hdiutil",
                        ["attach", dmgURL.path, "-nobrowse", "-readonly", "-quiet", "-mountpoint", mountDir.path]
                    )
                    guard mountStatus == 0 else {
                        throw ReleaseUpdateError.mountFailed
                    }

                    let sourceApp = mountDir.appendingPathComponent("CascadeDrop.app", isDirectory: true)
                    guard fm.fileExists(atPath: sourceApp.path) else {
                        throw ReleaseUpdateError.appBundleNotFoundInDMG
                    }

                    let stagedApp = parentDir.appendingPathComponent(".CascadeDrop.update.app", isDirectory: true)
                    if fm.fileExists(atPath: stagedApp.path) {
                        try fm.removeItem(at: stagedApp)
                    }
                    try fm.copyItem(at: sourceApp, to: stagedApp)
                    _ = runProcess("/usr/bin/xattr", ["-cr", stagedApp.path])

                    // Preserve the currently running app's certificate signing identity (if non-adhoc)
                    // so macOS TCC keeps Accessibility & Full Disk Access across updates without resetting!
                    if let currentAuthority = signingAuthority(of: currentAppURL) {
                        let newAuthority = signingAuthority(of: stagedApp)
                        if newAuthority != currentAuthority {
                            _ = runProcess(
                                "/usr/bin/codesign",
                                [
                                    "--force",
                                    "--deep",
                                    "--sign", currentAuthority,
                                    "--identifier", "com.cascadedrop.app",
                                    stagedApp.path
                                ]
                            )
                        }
                    }

                    continuation.resume(returning: stagedApp)
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    private nonisolated static func runProcess(_ executable: String, _ arguments: [String]) -> Int32 {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: executable)
        proc.arguments = arguments
        do {
            try proc.run()
            proc.waitUntilExit()
            return proc.terminationStatus
        } catch {
            return -1
        }
    }

    private static func replaceAppAndRelaunch(stagedAppURL: URL, targetAppURL: URL) {
        let pid = ProcessInfo.processInfo.processIdentifier
        let script = """
        while kill -0 \(pid) 2>/dev/null; do sleep 0.05; done
        rm -rf "$2"
        mv "$1" "$2"
        open -n "$2"
        """
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/bin/sh")
        proc.arguments = ["-c", script, "--", stagedAppURL.path, targetAppURL.path]
        try? proc.run()
        NSApp.terminate(nil)
    }
}
