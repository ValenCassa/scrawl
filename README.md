# Scrawl

Draw on top of your screen during presentations. A native macOS menu bar app built with Swift and AppKit.

Press a global shortcut (default **⌥⇧D**) and a transparent layer covers every display, including full-screen Keynote and PowerPoint. Draw, add arrows, boxes and text, or use the laser pointer. Press **Esc** or the shortcut again to go back to clicking normally.

## Install

```sh
make install   # builds Scrawl.app, copies it to ~/Applications and opens it
```

Other targets: `make run` (build and run from `./build`), `make dev` (`swift run`), `make clean`.

Requires macOS 14+ and the Xcode command line tools. No Accessibility or Screen Recording permission is needed.

## Default keys while drawing

All of these can be changed or removed in **Settings → Shortcuts**.

| Key | Action |
| --- | --- |
| P / H / L / A / R / O / T / X / E | Pen, highlighter, line, arrow, rectangle, ellipse, text, laser pointer, eraser |
| 1–8 | Colors (edit them in Settings → Colors) |
| [ / ] | Thinner / thicker |
| F | Fill rectangles and ellipses |
| W / B | Whiteboard / blackboard background |
| ⌘Z / ⇧⌘Z | Undo / redo |
| ⌫ | Clear everything |
| Tab | Show / hide the toolbar |
| Esc | Stop drawing (always works) |

While dragging, hold **⇧** for straight 45° lines, squares and circles, and **⌥** to draw shapes from the center.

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
  CanvasView.swift         drawing, mouse, eraser, text, laser, undo
  Shape.swift              shape model, rendering, hit testing
  Toolbar.swift            floating SwiftUI toolbar
  Settings.swift           persisted preferences, launch at login
  SettingsView.swift       settings window
  ShortcutRecorder.swift   click-to-record shortcut control
  HotKey.swift             global hotkey (Carbon RegisterEventHotKey)
  Actions.swift            bindable actions and default keys
```
