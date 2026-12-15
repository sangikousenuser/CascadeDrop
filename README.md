# CascadeDrop

An ultra-lightweight native macOS menu bar utility that lets you drag files from the Desktop or Finder straight into deeply nested subfolders via floating Liquid Glass cascade menus — without opening a single new Finder window.

Built with **Pure AppKit + Core Animation**, **zero external dependencies**, and an **event-driven 0.0% idle CPU** architecture.

![CascadeDrop Demo](docs/media/demo.gif)

<p align="center">
  <img src="docs/media/cascade-preview.png" width="49%" alt="CascadeDrop Liquid Glass Cascade" />
  <img src="docs/media/cascade-drop.png" width="49%" alt="CascadeDrop Drop Confirmation" />
</p>

## Features

- **Zero External Dependencies**: Uses only Apple system frameworks (`AppKit`, `CoreGraphics`, `ApplicationServices`, `UniformTypeIdentifiers`, `QuartzCore`).
- **Pure AppKit + Core Animation (No SwiftUI)**: All panels, rows, drop slots, and 120Hz ProMotion spring animations are built with `NSPanel`, `NSGlassEffectView` / `NSVisualEffectView`, `NSView`, `CALayer`, and `CASpringAnimation`.
- **Native Liquid Glass (macOS 26+)**: Automatically uses `NSGlassEffectView` on macOS 26+ while seamlessly falling back to dark glassmorphism (`NSVisualEffectView`) on macOS 14–15.
- **Multi-Language Localization**: Automatically follows macOS system language across 8 languages (`English`, `日本語`, `简体中文`, `繁體中文`, `한국어`, `Deutsch`, `Français`, `Español`).
- **Built-in Auto-Updater**: Checks GitHub Releases on launch (throttled to every 12h, zero polling timers) or from the menu bar, downloads the latest `.dmg`, swaps `CascadeDrop.app` cleanly, and relaunches automatically.
- **0.0% Idle CPU**: Completely event-driven via `.leftMouseDragged` + `NSPasteboard(name: .drag).changeCount` with `~100ms` settle debouncing before querying `AXUIElementCopyElementAtPosition`. Zero background polling when idle.
- **Pooled Panels & Cached Icons**: Reuses up to 6 `CascadePanel` instances and caches `16×16pt` row icons by `UTType`.
- **Smart Positioning & Safe Triangle**: Auto-expands left or right based on screen space, aligns child panels to the parent row, and protects diagonal cursor movement between parent and child panels.
- **Safe File Moves & `⌘Z` Undo**: Moves single or multiple files asynchronously without overwriting (auto-renames collisions like `Invoice December 2.pdf`), prevents moving folders into themselves/descendants, cancels cleanly on `Esc` or outside drop, and supports `⌘Z` in Finder/Desktop with a Liquid Glass HUD toast to restore moved files back to their original folder.
- **Minimal Drag-to-Grant Accessibility Prompt**: Opens System Settings and floats a clean pill (`Drag this icon into the list above`) with a curved arrow right over the Accessibility pane.
- **Built-in `#if DEBUG` Sandbox**: Test the full cascade, drop slot, suction landing, and reverse staggered dismissal animations on a mock desktop without touching real files.

## Requirements

- macOS 14.0 (Sonoma) or later
- Swift 5.9+ / Xcode Command Line Tools

## Download (DMG)

Download the latest Universal macOS `.dmg` (Apple Silicon + Intel) from [GitHub Releases](https://github.com/sangikousenuser/CascadeDrop/releases):

1. Open `CascadeDrop-*.dmg` and drag **CascadeDrop.app** to **Applications**.
2. Because this open-source build is ad-hoc signed (not Apple notarized), if macOS Gatekeeper warns on first launch, run:
   ```bash
   xattr -cr /Applications/CascadeDrop.app
   ```
3. Launch **CascadeDrop** from Applications.

## Quick Start (Build from Source)

### Build & Run as `.app` Bundle

```bash
./scripts/build-app.sh --release --install --run
```

### Build a Distributable `.dmg` Locally

```bash
./scripts/build-dmg.sh --universal --version 1.0.0
```

### Run via SwiftPM (Debug)

```bash
swift run CascadeDrop
```

### Run Unit Tests

```bash
swift test
```

## Permissions (Accessibility & Full Disk Access)

On first launch, CascadeDrop guides you through two minimal floating drag-to-grant steps:

1. **Accessibility** (`Privacy & Security > Accessibility`): Detects folders under the cursor on the Desktop and in Finder.
2. **Full Disk Access** (`Privacy & Security > Full Disk Access`): Allows seamless browsing and moving across Desktop, Documents, Downloads, and iCloud Drive without mid-drag folder prompts.

Simply drag the icon from the floating pill into the System Settings list and toggle it on.

> **Tip**: Install the `.app` outside `Desktop` / `Documents` / `Downloads` (e.g. `./scripts/build-app.sh --release --install --run` installs to `/Applications/CascadeDrop.app`) so dragging the app icon into System Settings never triggers a folder-access interruption.

## Architecture

```
Package.swift
Resources/
  Info.plist
scripts/
  build-app.sh
Sources/
  CascadeDrop/
    main.swift
  CascadeDropCore/
    Models/
      FileNode.swift              # File model, sorting, async directory listing
      IconCache.swift             # UTType-keyed NSCache (16x16 / 24x24)
      SafeTriangleGeometry.swift  # Diagonal cursor travel protection
      SmartPositioner.swift       # Screen-clamped left/right cascade placement
    UI/
      CascadeMetrics.swift        # Layout, color, and spring animation constants
      CascadeRowView.swift        # Reusable row view (normal / active / ancestor)
      DropSlotView.swift          # Animated drop slot & confirmation crossfade
      CascadePanel.swift          # Pooled dark glassmorphic NSPanel
      FloatingDragBadge.swift     # Cursor mini icon + 0.16s suction animation
      CascadeCoordinator.swift    # Spring-loading, safe triangle, reverse dismiss
      OnboardingWindowController.swift # Minimal floating drag-to-grant pill
    System/
      DragMonitor.swift           # Event-driven 0% idle CPU drag observer
      FinderAXInspector.swift     # Debounced Accessibility folder lookup
      SafeFileMover.swift         # Async collision-safe file mover
      AppBundleBuilder.swift      # Unsigned .app bundle packaging helper
      AppDelegate.swift           # LSUIElement NSStatusItem menu bar host
    Debug/
      SandboxWindowController.swift # #if DEBUG mock desktop verification window
Tests/
  CascadeDropTests/
    CascadeDropTests.swift
```

## License

MIT License — see [LICENSE](LICENSE) for details.
