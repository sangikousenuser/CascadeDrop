import XCTest
@testable import CascadeDropCore

final class CascadeDropTests: XCTestCase {

    // MARK: - FileNode Sorting

    func testFileNodeSortingFoldersNaturalAscendingThenFilesNewestFirst() {
        let t1 = Date(timeIntervalSince1970: 1_700_000_000)
        let t2 = Date(timeIntervalSince1970: 1_700_100_000)
        let t3 = Date(timeIntervalSince1970: 1_700_200_000)

        let nodes = [
            FileNode(url: URL(fileURLWithPath: "/tmp/old.pdf"), isDirectory: false, modificationDate: t1),
            FileNode(url: URL(fileURLWithPath: "/tmp/Folder 10"), isDirectory: true),
            FileNode(url: URL(fileURLWithPath: "/tmp/newest.pdf"), isDirectory: false, modificationDate: t3),
            FileNode(url: URL(fileURLWithPath: "/tmp/Folder 2"), isDirectory: true),
            FileNode(url: URL(fileURLWithPath: "/tmp/middle.pdf"), isDirectory: false, modificationDate: t2),
            FileNode(url: URL(fileURLWithPath: "/tmp/Alpha"), isDirectory: true)
        ]

        let sorted = FileNode.sort(nodes)
        XCTAssertEqual(
            sorted.map(\.name),
            ["Alpha", "Folder 2", "Folder 10", "newest.pdf", "middle.pdf", "old.pdf"]
        )
    }

    // MARK: - SafeTriangleGeometry

    func testSafeTriangleRightDirectionContainsDiagonalMovement() {
        let prev = CGPoint(x: 200, y: 300)
        let childFrame = CGRect(x: 260, y: 180, width: 220, height: 200)

        // Moving diagonally down-right toward child panel -> deferred
        XCTAssertTrue(
            SafeTriangle.shouldDeferHoverSwitch(
                previousPoint: prev,
                currentPoint: CGPoint(x: 225, y: 270),
                childFrame: childFrame,
                direction: .right
            )
        )

        // Moving straight down (no horizontal motion toward child) -> not deferred
        XCTAssertFalse(
            SafeTriangle.shouldDeferHoverSwitch(
                previousPoint: prev,
                currentPoint: CGPoint(x: 200, y: 260),
                childFrame: childFrame,
                direction: .right
            )
        )

        // Moving away (left) -> not deferred
        XCTAssertFalse(
            SafeTriangle.shouldDeferHoverSwitch(
                previousPoint: prev,
                currentPoint: CGPoint(x: 180, y: 280),
                childFrame: childFrame,
                direction: .right
            )
        )
    }

    func testSafeTriangleLeftDirectionContainsDiagonalMovement() {
        let prev = CGPoint(x: 500, y: 300)
        let childFrame = CGRect(x: 220, y: 180, width: 220, height: 200)

        XCTAssertTrue(
            SafeTriangle.shouldDeferHoverSwitch(
                previousPoint: prev,
                currentPoint: CGPoint(x: 470, y: 275),
                childFrame: childFrame,
                direction: .left
            )
        )
    }

    // MARK: - SmartPositioner

    func testSmartPositionerNearRightEdgeExpandsLeft() {
        let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let anchor = CGRect(x: 1320, y: 700, width: 80, height: 80)
        let size = CGSize(width: 210, height: 140)

        let placement = SmartPositioner.rootPlacement(
            anchorRect: anchor,
            panelSize: size,
            visibleFrame: screen
        )

        XCTAssertEqual(placement.direction, .left)
        XCTAssertEqual(placement.frame.maxX, anchor.minX - 6, accuracy: 0.5)
        XCTAssertTrue(screen.contains(placement.frame))
    }

    func testSmartPositionerNearLeftEdgeExpandsRight() {
        let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let anchor = CGRect(x: 40, y: 700, width: 80, height: 80)
        let size = CGSize(width: 210, height: 140)

        let placement = SmartPositioner.rootPlacement(
            anchorRect: anchor,
            panelSize: size,
            visibleFrame: screen
        )

        XCTAssertEqual(placement.direction, .right)
        XCTAssertEqual(placement.frame.minX, anchor.maxX + 6, accuracy: 0.5)
        XCTAssertTrue(screen.contains(placement.frame))
    }

    func testSmartPositionerChildFlipsWhenRunningOutOfSpaceAndAlignsTopRow() {
        let screen = CGRect(x: 0, y: 0, width: 1000, height: 800)
        let parentPanel = CGRect(x: 80, y: 400, width: 200, height: 200)
        let parentRow = CGRect(x: 86, y: 540, width: 188, height: 28)
        let childSize = CGSize(width: 250, height: 180)

        // Preferred left only has 80pt space (< 250pt), so it must flip right.
        let placement = SmartPositioner.childPlacement(
            parentPanelFrame: parentPanel,
            parentRowRect: parentRow,
            panelSize: childSize,
            preferredDirection: .left,
            visibleFrame: screen
        )

        XCTAssertEqual(placement.direction, .right)
        XCTAssertEqual(placement.frame.minX, parentPanel.maxX + 6, accuracy: 0.5)
        // Top row alignment: child.maxY == parentRow.maxY + 6
        XCTAssertEqual(placement.frame.maxY, parentRow.maxY + 6, accuracy: 0.5)
    }

    // MARK: - SafeFileMover

    func testSafeFileMoverRenamesDuplicatesAndMovesMultipleFiles() throws {
        let fm = FileManager.default
        let tempRoot = fm.temporaryDirectory.appendingPathComponent("CascadeDropTest-\(UUID().uuidString)")
        let srcDir = tempRoot.appendingPathComponent("src", isDirectory: true)
        let dstDir = tempRoot.appendingPathComponent("dst", isDirectory: true)
        try fm.createDirectory(at: srcDir, withIntermediateDirectories: true)
        try fm.createDirectory(at: dstDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tempRoot) }

        // Pre-existing duplicate in destination
        let existing = dstDir.appendingPathComponent("Invoice December.pdf")
        try Data("old".utf8).write(to: existing)

        let src1 = srcDir.appendingPathComponent("Invoice December.pdf")
        let src2 = srcDir.appendingPathComponent("Notes.txt")
        try Data("new1".utf8).write(to: src1)
        try Data("new2".utf8).write(to: src2)

        final class ResultBox: @unchecked Sendable {
            var value: Result<[URL], Error>?
        }
        let exp = expectation(description: "Move completes")
        let box = ResultBox()
        SafeFileMover.moveItems([src1, src2], to: dstDir) { result in
            box.value = result
            exp.fulfill()
        }
        wait(for: [exp], timeout: 5.0)

        let movedURLs = try XCTUnwrap(box.value?.get())
        XCTAssertEqual(movedURLs.map(\.lastPathComponent), ["Invoice December 2.pdf", "Notes.txt"])
        XCTAssertTrue(fm.fileExists(atPath: existing.path))
        XCTAssertTrue(fm.fileExists(atPath: dstDir.appendingPathComponent("Invoice December 2.pdf").path))
        XCTAssertTrue(fm.fileExists(atPath: dstDir.appendingPathComponent("Notes.txt").path))
        XCTAssertFalse(fm.fileExists(atPath: src1.path))
        XCTAssertFalse(fm.fileExists(atPath: src2.path))
    }

    func testSafeFileMoverRejectsMovingFolderIntoSelfOrDescendant() {
        let folder = URL(fileURLWithPath: "/tmp/Clients", isDirectory: true)
        let child = URL(fileURLWithPath: "/tmp/Clients/Juniper/2026", isDirectory: true)
        let sibling = URL(fileURLWithPath: "/tmp/Clients2", isDirectory: true)

        XCTAssertTrue(SafeFileMover.isSameOrDescendant(destination: folder, of: folder))
        XCTAssertTrue(SafeFileMover.isSameOrDescendant(destination: child, of: folder))
        XCTAssertFalse(SafeFileMover.isSameOrDescendant(destination: sibling, of: folder))
    }

    // MARK: - IconCache

    @MainActor
    func testIconCacheReturns16x16CachedImagesByUTType() {
        let cache = IconCache(countLimit: 16)
        let pdf1 = FileNode(url: URL(fileURLWithPath: "/tmp/a.pdf"), isDirectory: false)
        let pdf2 = FileNode(url: URL(fileURLWithPath: "/tmp/b.pdf"), isDirectory: false)
        let folder = FileNode(url: URL(fileURLWithPath: "/tmp/dir"), isDirectory: true)

        let img1 = cache.rowIcon(for: pdf1)
        let img2 = cache.rowIcon(for: pdf2)
        let folderImg = cache.rowIcon(for: folder)

        XCTAssertEqual(img1.size, NSSize(width: 16, height: 16))
        XCTAssertEqual(folderImg.size, NSSize(width: 16, height: 16))
        // Same UTType reuses exact cached NSImage instance
        XCTAssertTrue(img1 === img2)
        XCTAssertFalse(img1 === folderImg)
    }

    // MARK: - AccessibilityTargetResolver

    func testAccessibilityTargetResolverPrefersAppBundleOverExecutable() {
        let appURL = URL(fileURLWithPath: "/Applications/CascadeDrop.app", isDirectory: true)
        let execURL = URL(fileURLWithPath: "/Applications/CascadeDrop.app/Contents/MacOS/CascadeDrop")

        let resolved = AccessibilityTargetResolver.targetURL(
            bundleURL: appURL,
            executableURL: execURL,
            commandLineArg0: execURL.path
        )
        XCTAssertEqual(resolved, appURL)
    }

    func testAccessibilityTargetResolverFallsBackToExecutableForSwiftPMBuild() {
        let dirURL = URL(fileURLWithPath: "/tmp/project/.build/debug", isDirectory: true)
        let execURL = URL(fileURLWithPath: "/tmp/project/.build/debug/CascadeDrop")

        let resolved = AccessibilityTargetResolver.targetURL(
            bundleURL: dirURL,
            executableURL: execURL,
            commandLineArg0: execURL.path
        )
        XCTAssertEqual(resolved, execURL.resolvingSymlinksInPath().standardizedFileURL)
    }

    func testOnboardingPermissionStepsOpenExpectedSystemSettingsPanes() {
        XCTAssertTrue(OnboardingPermissionStep.accessibility.settingsURLString.hasSuffix("Privacy_Accessibility"))
        XCTAssertTrue(OnboardingPermissionStep.fullDiskAccess.settingsURLString.hasSuffix("Privacy_AllFiles"))
        XCTAssertTrue(OnboardingPermissionStep.accessibility.promptText(showStepNumbers: true).hasPrefix("1/2"))
        XCTAssertTrue(OnboardingPermissionStep.fullDiskAccess.promptText(showStepNumbers: true).hasPrefix("2/2"))
    }

    func testOnboardingStatePendingWelcomeConsumesOnce() throws {
        let suiteName = "CascadeDropTest-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        XCTAssertFalse(OnboardingState.consumePendingWelcomeAfterSetup(defaults: defaults))
        OnboardingState.markPendingWelcomeAfterSetup(defaults: defaults)
        XCTAssertTrue(OnboardingState.consumePendingWelcomeAfterSetup(defaults: defaults))
        XCTAssertFalse(OnboardingState.consumePendingWelcomeAfterSetup(defaults: defaults))
    }

    func testLocalizationLanguageDetectionAndTranslations() {
        XCTAssertEqual(AppLanguage.detect(preferredLanguages: ["ja-JP", "en-US"]), .ja)
        XCTAssertEqual(AppLanguage.detect(preferredLanguages: ["en-US"]), .en)
        XCTAssertEqual(AppLanguage.detect(preferredLanguages: ["zh-Hant-TW"]), .zhHant)
        XCTAssertEqual(AppLanguage.detect(preferredLanguages: ["zh-Hans-CN"]), .zhHans)
        XCTAssertEqual(AppLanguage.detect(preferredLanguages: ["ko-KR"]), .ko)
        XCTAssertEqual(AppLanguage.detect(preferredLanguages: ["de-DE"]), .de)
        XCTAssertEqual(AppLanguage.detect(preferredLanguages: ["fr-FR"]), .fr)
        XCTAssertEqual(AppLanguage.detect(preferredLanguages: ["es-ES"]), .es)

        for lang in AppLanguage.allCases {
            XCTAssertFalse(L10n.string("welcome.title", language: lang).isEmpty)
            XCTAssertFalse(L10n.string("menu.quit", language: lang).isEmpty)
            XCTAssertFalse(L10n.string("onboarding.accessibility", language: lang).isEmpty)
            XCTAssertNotEqual(L10n.string("welcome.title", language: lang), "welcome.title")
        }
    }

    @MainActor
    func testLiquidGlassSurfaceInitializesForCurrentMacOS() {
        let surface = LiquidGlassSurfaceView(
            cornerRadius: 12,
            tintColor: CascadeMetrics.panelDarkTint
        )
        surface.frame = NSRect(x: 0, y: 0, width: 220, height: 140)
        surface.layoutSubtreeIfNeeded()

        if ProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 26 {
            XCTAssertTrue(surface.isUsingLiquidGlass)
        }
        XCTAssertEqual(surface.contentContainer.frame.size, NSSize(width: 220, height: 140))
    }

    func testOnboardingPositionerAdaptsWithoutOverlappingSettingsRows() {
        let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)

        // Plenty of space to the right -> place on right with arrow pointing left
        let leftSettings = CGRect(x: 60, y: 80, width: 720, height: 760)
        let rightPlace = OnboardingPositioner.placement(settingsRect: leftSettings, visibleFrame: screen)
        XCTAssertEqual(rightPlace.arrowMode, .pointLeft)
        XCTAssertTrue(screen.contains(rightPlace.windowFrame))

        // Tall and wide settings filling horizontal space -> place at top with side-down arrow
        let fullSettings = CGRect(x: 100, y: 20, width: 1240, height: 840)
        let topPlace = OnboardingPositioner.placement(settingsRect: fullSettings, visibleFrame: screen)
        XCTAssertEqual(topPlace.arrowMode, .sideCurveDown)
        XCTAssertTrue(screen.contains(topPlace.windowFrame))

        // Settings pushed to right edge -> place on left with arrow pointing right
        let rightSettings = CGRect(x: 680, y: 80, width: 720, height: 760)
        let leftPlace = OnboardingPositioner.placement(settingsRect: rightSettings, visibleFrame: screen)
        XCTAssertEqual(leftPlace.arrowMode, .pointRight)
        XCTAssertTrue(screen.contains(leftPlace.windowFrame))
    }

    @MainActor
    func testMixedPanelDropSlotDoesNotOscillateBetweenFolderAndFile() {
        let dir = URL(fileURLWithPath: "/tmp/mixed", isDirectory: true)
        let folder = FileNode(url: dir.appendingPathComponent("Subfolder", isDirectory: true), isDirectory: true)
        let file = FileNode(url: dir.appendingPathComponent("Report.pdf"), isDirectory: false, modificationDate: Date())

        let panel = CascadePanel()
        let size = CascadePanel.preferredSize(for: [folder, file], maxHeight: 400)
        let cardFrame = CGRect(x: 300, y: 300, width: size.width, height: size.height)
        panel.configure(depth: 0, directoryURL: dir, nodes: [folder, file], cardFrame: cardFrame, direction: .right, maxAllowedHeight: 400)

        // Initially closed: row 0 is folder, row 1 is file
        XCTAssertFalse(panel.isDropSlotOpen)
        let folderFrameClosed = panel.rowFrameInScreen(at: 0)!
        let fileFrameClosed = panel.rowFrameInScreen(at: 1)!
        XCTAssertEqual(panel.rowIndex(at: CGPoint(x: folderFrameClosed.midX, y: folderFrameClosed.midY)), 0)
        XCTAssertEqual(panel.rowIndex(at: CGPoint(x: fileFrameClosed.midX, y: fileFrameClosed.midY)), 1)

        // Open drop slot: rows shift down by exactly 28pt and hit-testing matches shifted frames
        panel.setDropSlotOpen(true, animated: false)
        XCTAssertTrue(panel.isDropSlotOpen)
        let folderFrameOpen = panel.rowFrameInScreen(at: 0)!
        let fileFrameOpen = panel.rowFrameInScreen(at: 1)!
        XCTAssertEqual(folderFrameClosed.midY - folderFrameOpen.midY, CascadeMetrics.rowHeight, accuracy: 1.0)
        XCTAssertEqual(panel.rowIndex(at: CGPoint(x: folderFrameOpen.midX, y: folderFrameOpen.midY)), 0)
        XCTAssertEqual(panel.rowIndex(at: CGPoint(x: fileFrameOpen.midX, y: fileFrameOpen.midY)), 1)
        // Top area is now drop slot (rowIndex == nil, isPointInDropSlotArea == true)
        XCTAssertTrue(panel.isPointInDropSlotArea(CGPoint(x: folderFrameClosed.midX, y: folderFrameClosed.midY)))
        XCTAssertNil(panel.rowIndex(at: CGPoint(x: folderFrameClosed.midX, y: folderFrameClosed.midY)))

        panel.resetAndOrderOut()
    }

    // MARK: - ReleaseUpdater (SemVer & GitHub Release Parsing)

    func testSemVerComparisonHandlesPrefixAndMultiDigitVersions() throws {
        let v120 = try XCTUnwrap(SemVer("1.2.0"))
        let v121 = try XCTUnwrap(SemVer("v1.2.1"))
        let v1100 = try XCTUnwrap(SemVer("v1.10.0"))
        let v20 = try XCTUnwrap(SemVer("2.0"))

        XCTAssertTrue(v120 < v121)
        XCTAssertTrue(v121 < v1100)
        XCTAssertTrue(v1100 < v20)
        XCTAssertEqual(SemVer("v1.2"), SemVer("1.2.0"))
        XCTAssertNil(SemVer("not-a-version"))
    }

    func testGitHubReleaseParsingFindsDMGAssetAndComparesVersion() throws {
        let json = """
        {
          "tag_name": "v1.3.0",
          "html_url": "https://github.com/sangikousenuser/CascadeDrop/releases/tag/v1.3.0",
          "body": "Release notes",
          "assets": [
            {
              "name": "CascadeDrop-1.3.0.dmg.sha256",
              "browser_download_url": "https://github.com/sangikousenuser/CascadeDrop/releases/download/v1.3.0/CascadeDrop-1.3.0.dmg.sha256"
            },
            {
              "name": "CascadeDrop-1.3.0.dmg",
              "browser_download_url": "https://github.com/sangikousenuser/CascadeDrop/releases/download/v1.3.0/CascadeDrop-1.3.0.dmg"
            }
          ]
        }
        """
        let release = try ReleaseUpdater.parseReleaseJSON(Data(json.utf8))
        XCTAssertEqual(release.tagName, "v1.3.0")
        XCTAssertEqual(release.dmgAsset?.name, "CascadeDrop-1.3.0.dmg")
        XCTAssertTrue(ReleaseUpdater.isNewerRelease(release, than: "1.2.1"))
        XCTAssertFalse(ReleaseUpdater.isNewerRelease(release, than: "1.3.0"))
        XCTAssertFalse(ReleaseUpdater.isNewerRelease(release, than: "2.0.0"))
    }

    func testParseSigningAuthorityExtractsLeafCertificateAndIgnoresAdhoc() {
        let certOutput = """
        Executable=/Applications/CascadeDrop.app/Contents/MacOS/CascadeDrop
        Identifier=com.cascadedrop.app
        Authority=Developer ID Application: Example Dev (TEAM123456)
        Authority=Developer ID Certification Authority
        Authority=Apple Root CA
        """
        XCTAssertEqual(
            ReleaseUpdater.parseSigningAuthority(fromCodesignOutput: certOutput),
            "Developer ID Application: Example Dev (TEAM123456)"
        )

        let adhocOutput = """
        Executable=/Applications/CascadeDrop.app/Contents/MacOS/CascadeDrop
        Identifier=com.cascadedrop.app
        Signature=adhoc
        """
        XCTAssertNil(ReleaseUpdater.parseSigningAuthority(fromCodesignOutput: adhocOutput))
    }

    // MARK: - MoveUndoManager & Restore

    @MainActor
    func testMoveUndoRestoresFileToOriginalFolderAndNotifiesHUD() throws {
        let fm = FileManager.default
        let tempRoot = fm.temporaryDirectory.appendingPathComponent("CascadeDropUndo-\(UUID().uuidString)")
        let srcDir = tempRoot.appendingPathComponent("Desktop", isDirectory: true)
        let dstDir = tempRoot.appendingPathComponent("Clients/Invoices", isDirectory: true)
        try fm.createDirectory(at: srcDir, withIntermediateDirectories: true)
        try fm.createDirectory(at: dstDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tempRoot) }

        let origURL = srcDir.appendingPathComponent("Invoice December.pdf")
        let movedURL = dstDir.appendingPathComponent("Invoice December 2.pdf")
        try Data("pdf".utf8).write(to: movedURL)

        let manager = MoveUndoManager()
        manager.setHotkeyMonitoringAllowed(false)
        manager.recordMove(pairs: [MovedItemPair(originalURL: origURL, movedURL: movedURL)])
        XCTAssertTrue(manager.canUndo)
        XCTAssertEqual(manager.latestRecord?.primaryDisplayName, "Invoice December.pdf")

        let exp = expectation(description: "Undo restores file")
        var restoredResult: UndoRestoreResult?
        manager.onUndoCompleted = { result in
            restoredResult = result
            exp.fulfill()
        }

        XCTAssertTrue(manager.undoLastMove())
        wait(for: [exp], timeout: 5.0)

        XCTAssertFalse(manager.canUndo)
        XCTAssertEqual(restoredResult?.originalPrimaryName, "Invoice December.pdf")
        XCTAssertEqual(restoredResult?.restoredURLs.first?.standardizedFileURL, origURL.standardizedFileURL)
        XCTAssertTrue(fm.fileExists(atPath: origURL.path))
        XCTAssertFalse(fm.fileExists(atPath: movedURL.path))
    }
}
