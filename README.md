# CascadeDrop

An ultra-lightweight native macOS menu bar utility that lets you drag files from the Desktop or Finder straight into deeply nested subfolders via floating translucent cascade menus — without opening a single new Finder window.

Built with **Pure AppKit + Core Animation**, **zero external dependencies**, and an **event-driven 0.0% idle CPU** architecture.

## Features

- **Zero External Dependencies**: Uses only Apple system frameworks (`AppKit`, `CoreGraphics`, `ApplicationServices`, `UniformTypeIdentifiers`, `QuartzCore`).
- **Pure AppKit + Core Animation (No SwiftUI)**: All panels, rows, drop slots, and 120Hz ProMotion spring animations are built with `NSPanel`, `NSVisualEffectView`, `NSView`, `CALayer`, and `CASpringAnimation`.
- **0.0% Idle CPU**: Completely event-driven via `.leftMouseDragged` + `NSPasteboard(name: .drag).changeCount` with `~100ms` settle debouncing before querying `AXUIElementCopyElementAtPosition`. Zero background polling when idle.
- **Pooled Panels & Cached Icons**: Reuses up to 6 `CascadePanel` instances and caches `16×16pt` row icons by `UTType`.
- **Smart Positioning & Safe Triangle**: Auto-expands left or right based on screen space, aligns child panels to the parent row, and protects diagonal cursor movement between parent and child panels.
- **Safe File Moves**: Moves single or multiple files asynchronously without overwriting (auto-renames collisions like `Invoice December 2.pdf`), prevents moving folders into themselves/descendants, and cancels cleanly on `Esc` or outside drop.
- **Minimal Drag-to-Grant Accessibility Prompt**: Opens System Settings and floats a clean pill (`Drag this icon into the list above`) with a curved arrow right over the Accessibility pane.
- **Built-in `#if DEBUG` Sandbox**: Test the full cascade, drop slot, suction landing, and reverse staggered dismissal animations on a mock desktop without touching real files.

## Requirements

- macOS 14.0 (Sonoma) or later
- Swift 5.9+ / Xcode Command Line Tools

## Quick Start

### Build & Run as `.app` Bundle (Recommended)

```bash
./scripts/build-app.sh --run
```

For a Release build (excludes the `#if DEBUG` Sandbox):

```bash
./scripts/build-app.sh --release --run
```

### Run via SwiftPM (Debug)

```bash
swift run CascadeDrop
```

### Run Unit Tests

```bash
swift test
```

## Accessibility Permission

On first launch without Accessibility permission, CascadeDrop opens **System Settings > Privacy & Security > Accessibility** and displays a minimal floating pill at the bottom of the Settings window. Drag the app icon from the pill into the list and enable the toggle.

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
