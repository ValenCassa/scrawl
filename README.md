# Scrawl

Draw on top of your screen during presentations. A native macOS menu bar app built with Swift and AppKit.

Press a global shortcut (default **⌥⇧D**) and a transparent layer covers every display, including full-screen Keynote and PowerPoint. Draw, add arrows, boxes and text, or use the laser pointer. Press **Esc** or the shortcut again to go back to clicking normally.

## Install

```sh
curl -fsSL https://raw.githubusercontent.com/ValenCassa/scrawl/main/install.sh | bash
```

This installs Scrawl to `~/Applications` and opens it. Run it again to update. On Apple Silicon it downloads the latest release; on Intel Macs it builds from source, which needs the Xcode Command Line Tools.

```sh
curl -fsSL https://raw.githubusercontent.com/ValenCassa/scrawl/main/install.sh | bash -s -- --source     # always build from source
curl -fsSL https://raw.githubusercontent.com/ValenCassa/scrawl/main/install.sh | bash -s -- --uninstall  # remove app and settings
```

Requires macOS 14+. No Accessibility or Screen Recording permission is needed.

### Updates

Scrawl checks GitHub for a new release on launch and every 6 hours. When one is out, **Update to X.Y.Z…** appears at the top of the menu bar menu; it downloads the release, swaps the app in place and relaunches. You can also use **Check for Updates…**, the Updates section in Settings, or `scrawl://update`. Automatic checks can be turned off in Settings.

### From a clone

```sh
make install   # build, copy to ~/Applications and open
make run       # build and run from ./build
make dev       # swift run
make publish   # zip the app and create a GitHub release for the version in Info.plist (bump it first)
make icons     # regenerate the icons from Resources/Art/scribble-source.png
```

## Default keys while drawing

All of these can be changed or removed in **Settings → Shortcuts**.

| Key | Action |
| --- | --- |
| V | Select |
| P / H / L / A / R / O / T / X / E | Pen, highlighter, line, arrow, rectangle, ellipse, text, laser pointer, eraser |
| 1–8 | Colors (edit them in Settings → Colors) |
| [ / ] | Thinner / thicker |
| F | Fill rectangles and ellipses |
| W / B | Whiteboard / blackboard background |
| ⌫ | Delete selection |
| ⌘D / ⌘A | Duplicate selection / select all |
| ← ↑ → ↓ | Nudge selection (hold ⇧ for 10pt) |
| ⌘Z / ⇧⌘Z | Undo / redo |
| ⌘⌫ | Clear everything |
| Tab | Show / hide the toolbar |
| Esc | Deselect, then stop drawing (always works) |

While dragging, hold **⇧** for straight 45° lines, squares and circles, and **⌥** to draw shapes from the center.

### Selecting and editing, like Excalidraw

- After you draw a rectangle, ellipse, line, arrow or text, Scrawl switches to Select with the new shape selected, like Excalidraw. Pen, highlighter, laser and eraser stay active. Turn this off in Settings.
- Click a shape to select it (clicking inside an empty rectangle or ellipse works too). Drag it to move, drag a corner to resize, drag the circle above it to rotate. Hold ⇧ to lock the axis, keep proportions, or snap rotation to 15°.
- ⇧-click adds or removes shapes; drag on empty space to box-select.
- Changing color, stroke or fill while something is selected restyles it.
- One click on text selects it; double-click to edit it. Double-click empty space to add text.

### Text

Press **T** (or pick the text tool), then click where the text should go and type. **↩** adds a line; **Esc**, **⌘↩** or clicking away finishes. Text uses [Excalifont](https://plus.excalidraw.com/excalifont) (OFL-1.1), bundled with the app.

## Automation

`scrawl://toggle`, `scrawl://start`, `scrawl://stop`, `scrawl://settings` and `scrawl://update` work from Raycast, Shortcuts or a Stream Deck. Use `open -g "scrawl://toggle"` so the app you're presenting stays in front.

## Settings

Open them from the menu bar icon, or by launching Scrawl again if you hid the icon.

- Global start/stop shortcut
- Launch at login
- Show or hide the menu bar icon
- Show the toolbar when drawing starts
- Keep drawings between sessions, or start each one with a clean screen
- Every in-drawing shortcut
- The 8-color palette

## Layout

```
Sources/Scrawl/
  AppDelegate.swift        menu bar item, settings window
  OverlayController.swift  one transparent panel per display, enter/exit, key → action
  CanvasView.swift         drawing, selection, eraser, text, laser, undo
  Shape.swift              shape model, rendering, hit testing, transforms
  Fonts.swift              registers the bundled Excalifont
  Toolbar.swift            floating SwiftUI toolbar
  Settings.swift           persisted preferences, launch at login
  SettingsView.swift       settings window
  ShortcutRecorder.swift   click-to-record shortcut control
  HotKey.swift             global hotkey (Carbon RegisterEventHotKey)
  Actions.swift            bindable actions and default keys
```
