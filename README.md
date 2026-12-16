# Blueprint Notes

**Your desktop is the notebook.** Blueprint Notes is a tiny macOS menu bar app that pins your notes straight onto your wallpaper, drawn as white blocks on a technical-drawing blueprint, complete with grid paper, zone markers (A–F, 1–8) and a title block.

No windows to keep open, no widgets to find. Write a note, and it's on your desktop.

[![Latest release](https://img.shields.io/github/v/release/salahasfan02/blueprint-notes?label=download&color=1f4fa8)](https://github.com/salahasfan02/blueprint-notes/releases/latest)
![macOS 14+](https://img.shields.io/badge/macOS-14%2B-1f4fa8)
![Apple Silicon and Intel](https://img.shields.io/badge/Apple%20Silicon%20%2B%20Intel-universal-1f4fa8)

![Blueprint Notes wallpaper](screenshots/blueprint.jpg)

## Download

1. Grab **`BlueprintNotes.zip`** from the [latest release](https://github.com/salahasfan02/blueprint-notes/releases/latest).
2. Unzip it and drag **BlueprintNotes** into your **Applications** folder.
3. Open it. A grid icon appears in your menu bar.

> **"Apple could not verify…" warning?** The app isn't notarised by Apple (that needs a paid developer account), so macOS blocks it the first time.
> Open **System Settings → Privacy & Security**, scroll down and click **Open Anyway**. Or run this once in Terminal:
>
> ```bash
> xattr -dr com.apple.quarantine "/Applications/BlueprintNotes.app"
> ```
>
> Prefer not to? [Build it yourself](#build-from-source) from the source in this repo. It's one Swift file.

## Features

- **Lives in the menu bar.** Click the grid icon → **Add Note…**, type, press <kbd>⌘</kbd><kbd>↩</kbd>. The note appears on your wallpaper.
- **Arrange window.** A live, screen-shaped preview of your blueprint. Drag blocks to move them, double-click to edit, right-click to delete.
- **Zone references.** Every block is labelled with its number and grid zone (`NOTE 03 · ZONE C5`), just like a real drawing.
- **Backgrounds.** Six presets (Blueprint, Midnight, Graphite, Forest, Oxblood, Violet) or **any image of your own**, with the grid drawn over it.
- **Stays put.** The notes are part of the wallpaper itself, so they remain visible even when the app isn't running.
- **Safe to try.** Your original wallpaper is remembered. **Restore Original Wallpaper** puts it back.
- **Fits your screen.** It renders at your display's native Retina resolution and keeps clear of the menu bar and Dock.

### Arrange window

Move, edit and delete blocks on a live preview of your desktop. The palette button switches backgrounds, and **+** adds a note.

![Arrange window](screenshots/arrange-window.jpg)

### Backgrounds

| Midnight | Graphite |
| --- | --- |
| ![Midnight](screenshots/midnight.jpg) | ![Graphite](screenshots/graphite.jpg) |
| **Forest** | **Your own image** |
| ![Forest](screenshots/forest.jpg) | ![Custom image](screenshots/custom-image.jpg) |

## Build from source

You need macOS 14 Sonoma or later, plus Xcode **or** just the Command Line Tools (`xcode-select --install`).

```bash
git clone https://github.com/salahasfan02/blueprint-notes.git
cd blueprint-notes
./build.sh
open BlueprintNotes.app
```

`build.sh` makes a universal app that runs on both Apple Silicon and Intel Macs. To keep it around, drag `BlueprintNotes.app` into `/Applications`. To start it when you log in, add it under **System Settings → General → Login Items**.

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
