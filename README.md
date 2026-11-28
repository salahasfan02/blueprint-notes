# Blueprint Notes

**Your desktop is the notebook.** Blueprint Notes is a tiny macOS menu bar app that pins your notes straight onto your wallpaper, drawn as white blocks on a technical-drawing blueprint, complete with grid paper, zone markers (A–F, 1–8) and a title block.

No windows to keep open, no widgets to find. Write a note, and it's on your desktop.

![Blueprint Notes wallpaper](screenshots/blueprint.jpg)

## Features

- **Lives in the menu bar.** Click the grid icon → **Add Note…**, type, press <kbd>⌘</kbd><kbd>↩</kbd>. The note appears on your wallpaper.
- **Arrange window.** A live, screen-shaped preview of your blueprint. Drag blocks to move them, double-click to edit, right-click to delete.
- **Zone references.** Every block is labelled with its number and grid zone (`NOTE 03 · ZONE C5`), just like a real drawing.
- **Backgrounds.** Six presets (Blueprint, Midnight, Graphite, Forest, Oxblood, Violet) or **any image of your own**, with the grid drawn over it.
- **Stays put.** The notes are part of the wallpaper itself, so they remain visible even when the app isn't running.
- **Safe to try.** Your original wallpaper is remembered. **Restore Original Wallpaper** puts it back.
- **Fits your screen.** It renders at your display's native Retina resolution and keeps clear of the menu bar and Dock.

### Background presets

| Midnight | Graphite | Forest |
| --- | --- | --- |
| ![Midnight](screenshots/midnight.jpg) | ![Graphite](screenshots/graphite.jpg) | ![Forest](screenshots/forest.jpg) |

## Requirements

- macOS 14 Sonoma or later
- Xcode **or** just the Command Line Tools (`xcode-select --install`)

## Build & run

```bash
git clone https://github.com/salahasfan02/blueprint-notes.git
cd blueprint-notes
./build.sh
open BlueprintNotes.app
```

To keep it around, drag `BlueprintNotes.app` into `/Applications`. To start it when you log in, add it under **System Settings → General → Login Items**.

## How it works

The whole app is a single SwiftUI file, [`main.swift`](main.swift).

1. Notes are saved as JSON in `~/Library/Application Support/BlueprintNotes/notes.json`.
2. One SwiftUI view, `BlueprintCanvas`, draws the blueprint and the note blocks. The Arrange window shows that view directly, and the same view is rendered to a PNG with `ImageRenderer` at each screen's size and scale.
3. The PNG is set as the desktop picture with `NSWorkspace.setDesktopImageURL`. Every save writes a freshly named file, because macOS caches wallpapers by path.

Want to try the drawing without touching your wallpaper? Render a sample:

```bash
./BlueprintNotes.app/Contents/MacOS/BlueprintNotes --render preview.png Graphite
```

The last argument is a preset name or a path to an image.

## Known limitations

- macOS only changes the wallpaper on the **current Space**. Other Spaces keep their own wallpaper.
- With several displays, every display shows all of your notes.
- Desktop icons, if you show them, sit on top of the wallpaper and can cover notes.
