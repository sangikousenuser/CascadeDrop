import AppKit
import Foundation

/// Creates or relaunches an unsigned `.app` bundle for CascadeDrop.
@MainActor
public enum AppBundleBuilder {
    public static let bundleIdentifier = "com.cascadedrop.app"

    public static var isRunningAsAppBundle: Bool {
        Bundle.main.bundleURL.pathExtension.lowercased() == "app"
    }

    public static func packageAndLaunchAppBundle() throws -> URL {
        let execURL = AccessibilityTargetResolver.targetURL()
        let appURL = preferredAppBundleDestination(fromExecutable: execURL)

        let contentsURL = appURL.appendingPathComponent("Contents", isDirectory: true)
        let macOSURL = contentsURL.appendingPathComponent("MacOS", isDirectory: true)
        let destExecURL = macOSURL.appendingPathComponent("CascadeDrop")
        let destPlistURL = contentsURL.appendingPathComponent("Info.plist")

        let fm = FileManager.default
        if fm.fileExists(atPath: appURL.path) {
            try fm.removeItem(at: appURL)
        }
        try fm.createDirectory(at: macOSURL, withIntermediateDirectories: true)
        try fm.copyItem(at: execURL, to: destExecURL)
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: destExecURL.path)

        try Data(infoPlistXML.utf8).write(to: destPlistURL, options: .atomic)

        // Ad-hoc local bundle seal (no certificate required) so macOS System Settings accepts drag-and-drop.
        let signProcess = Process()
        signProcess.executableURL = URL(fileURLWithPath: "/usr/bin/codesign")
        signProcess.arguments = ["--force", "--deep", "--sign", "-", "--identifier", bundleIdentifier, appURL.path]
        try? signProcess.run()
        signProcess.waitUntilExit()

        launchAppBundleAndTerminate(appURL)
        return appURL
    }

    public static func relaunchCurrentAppBundle() {
        let appURL = Bundle.main.bundleURL
        guard appURL.pathExtension.lowercased() == "app" else { return }
        launchAppBundleAndTerminate(appURL)
    }

    private static func launchAppBundleAndTerminate(_ appURL: URL) {
        let pid = ProcessInfo.processInfo.processIdentifier
        let launcher = Process()
        launcher.executableURL = URL(fileURLWithPath: "/bin/sh")
        launcher.arguments = [
            "-c",
            "while kill -0 \(pid) 2>/dev/null; do sleep 0.05; done; open -n \"$1\"",
            "--",
            appURL.path
        ]
        try? launcher.run()
        NSApp.terminate(nil)
    }

    public static func preferredAppBundleDestination(fromExecutable execURL: URL) -> URL {
        let pathComponents = execURL.standardizedFileURL.pathComponents
        if let buildIdx = pathComponents.firstIndex(of: ".build"), buildIdx > 1 {
            let workspaceComponents = Array(pathComponents[0..<buildIdx])
            let workspaceURL = NSString.path(withComponents: workspaceComponents)
            let buildDir = URL(fileURLWithPath: workspaceURL, isDirectory: true)
                .appendingPathComponent("build", isDirectory: true)
            try? FileManager.default.createDirectory(at: buildDir, withIntermediateDirectories: true)
            return buildDir.appendingPathComponent("CascadeDrop.app", isDirectory: true)
        }

        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let folder = appSupport.appendingPathComponent("CascadeDrop", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder.appendingPathComponent("CascadeDrop.app", isDirectory: true)
    }

    private static let infoPlistXML = """
    <?xml version="1.0" encoding="UTF-8"?>
    <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
    <plist version="1.0">
    <dict>
        <key>CFBundleDevelopmentRegion</key>
        <string>en</string>
        <key>CFBundleExecutable</key>
        <string>CascadeDrop</string>
        <key>CFBundleIdentifier</key>
        <string>com.cascadedrop.app</string>
        <key>CFBundleInfoDictionaryVersion</key>
        <string>6.0</string>
        <key>CFBundleName</key>
        <string>CascadeDrop</string>
        <key>CFBundlePackageType</key>
        <string>APPL</string>
        <key>CFBundleShortVersionString</key>
        <string>1.0.0</string>
        <key>CFBundleVersion</key>
        <string>1</string>
        <key>LSMinimumSystemVersion</key>
        <string>14.0</string>
        <key>LSUIElement</key>
        <true/>
        <key>NSPrincipalClass</key>
        <string>NSApplication</string>
        <key>NSHighResolutionCapable</key>
        <true/>
    </dict>
    </plist>
    """
}
