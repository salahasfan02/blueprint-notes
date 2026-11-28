// Blueprint Notes — a menu bar app that pins notes as blocks on a blueprint desktop wallpaper.
import SwiftUI
import AppKit
import UniformTypeIdentifiers

// MARK: - Model

struct Note: Codable, Identifiable, Equatable {
    var id = UUID()
    var text: String
    var x: Double // block centre, 0...1 of canvas width
    var y: Double // block centre, 0...1 of canvas height
    var created = Date()
}

/// What sits behind the grid: a preset gradient, or the user's own image.
struct Backdrop {
    var colors: [Color]
    var image: NSImage?
}

@MainActor final class Store: ObservableObject {
    static let customImage = "Custom Image"
    static let themes: [(name: String, colors: [Color])] = [
        ("Blueprint", [Color(red: 0.14, green: 0.38, blue: 0.76), Color(red: 0.04, green: 0.18, blue: 0.48)]),
        ("Midnight", [Color(red: 0.10, green: 0.14, blue: 0.28), Color(red: 0.02, green: 0.03, blue: 0.09)]),
        ("Graphite", [Color(red: 0.24, green: 0.25, blue: 0.27), Color(red: 0.08, green: 0.08, blue: 0.09)]),
        ("Forest", [Color(red: 0.10, green: 0.40, blue: 0.32), Color(red: 0.02, green: 0.15, blue: 0.12)]),
        ("Oxblood", [Color(red: 0.50, green: 0.13, blue: 0.15), Color(red: 0.18, green: 0.03, blue: 0.05)]),
        ("Violet", [Color(red: 0.36, green: 0.22, blue: 0.66), Color(red: 0.12, green: 0.06, blue: 0.28)]),
    ]
    @Published var theme = UserDefaults.standard.string(forKey: "theme") ?? "Blueprint"
    @Published var imagePath = UserDefaults.standard.string(forKey: "backgroundImage")
    private var image: NSImage?
    static let shared = Store()
    @Published var notes: [Note] = []
    @Published var editingID: UUID?
    @Published var editSession = UUID()

    static let dir: URL = {
        let d = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("BlueprintNotes")
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }()
    private var file: URL { Self.dir.appendingPathComponent("notes.json") }

    init() {
        if let d = try? Data(contentsOf: file), let n = try? JSONDecoder().decode([Note].self, from: d) { notes = n }
        if let p = imagePath { image = NSImage(contentsOfFile: p) }
    }

    var backdrop: Backdrop { Self.backdrop(theme, image: image) }

    static func backdrop(_ theme: String, image: NSImage?) -> Backdrop {
        if theme == customImage, let image { return Backdrop(colors: themes[0].colors, image: image) }
        return Backdrop(colors: themes.first { $0.name == theme }?.colors ?? themes[0].colors)
    }

    func setTheme(_ name: String) {
        theme = name
        UserDefaults.standard.set(name, forKey: "theme")
        save()
    }

    func chooseImage() {
        NSApp.activate(ignoringOtherApps: true)
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.message = "Choose a background image for your notes"
        guard panel.runModal() == .OK, let src = panel.url, let img = NSImage(contentsOf: src) else { return }
        // Copy it in, so moving or deleting the original doesn't break the wallpaper.
        let dest = Self.dir.appendingPathComponent("background-\(Int(Date().timeIntervalSince1970)).\(src.pathExtension)")
        do { try FileManager.default.copyItem(at: src, to: dest) }
        catch { NSLog("BlueprintNotes: image copy failed: \(error)"); return }
        if let old = imagePath { try? FileManager.default.removeItem(atPath: old) }
        image = img
        imagePath = dest.path
        UserDefaults.standard.set(dest.path, forKey: "backgroundImage")
        setTheme(Self.customImage)
    }

    var editingNote: Note? { notes.first { $0.id == editingID } }

    func save() {
        do { try JSONEncoder().encode(notes).write(to: file, options: .atomic) }
        catch { NSLog("BlueprintNotes: save failed: \(error)") }
        Wallpaper.apply(notes, backdrop)
    }

    func beginEdit(_ id: UUID?) { editingID = id; editSession = UUID() }

    func commit(_ text: String) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        if let i = notes.firstIndex(where: { $0.id == editingID }) { notes[i].text = t }
        else { let p = freeSpot(); notes.append(Note(text: t, x: p.x, y: p.y)) }
        save()
    }

    func move(_ id: UUID, _ x: Double, _ y: Double) {
        guard let i = notes.firstIndex(where: { $0.id == id }) else { return }
        notes[i].x = x; notes[i].y = y; save()
    }

    func delete(_ id: UUID) { notes.removeAll { $0.id == id }; save() }

    // Picks the slot furthest from existing blocks; skips the title-block corner.
    private func freeSpot() -> CGPoint {
        let slots = [0.22, 0.47, 0.72].flatMap { y in [0.15, 0.36, 0.57, 0.78].map { CGPoint(x: $0, y: y) } }
            .filter { !($0.x > 0.7 && $0.y > 0.7) }
        return slots.max { a, b in minDist(a) < minDist(b) } ?? CGPoint(x: 0.5, y: 0.5)
    }
    private func minDist(_ p: CGPoint) -> Double {
        notes.map { hypot($0.x - p.x, $0.y - p.y) }.min() ?? .infinity
    }
}

// MARK: - Wallpaper

@MainActor enum Wallpaper {
    private static let originalKey = "originalWallpaper"

    /// Keeps the drawing clear of the menu bar and Dock, as fractions of screen height.
    static func insets(_ s: NSScreen) -> EdgeInsets {
        let f = s.frame, v = s.visibleFrame, h = f.height, m = 0.022
        return EdgeInsets(top: (f.maxY - v.maxY) / h + m, leading: (v.minX - f.minX) / h + m,
                          bottom: (v.minY - f.minY) / h + m, trailing: (f.maxX - v.maxX) / h + m)
    }

    static func render(_ notes: [Note], _ backdrop: Backdrop, size: CGSize, insets: EdgeInsets, scale: CGFloat) -> Data? {
        let r = ImageRenderer(content: BlueprintCanvas(notes: notes, backdrop: backdrop, insets: insets).frame(width: size.width, height: size.height))
        r.scale = scale
        guard let cg = r.cgImage else { return nil }
        return NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:])
    }

    static func apply(_ notes: [Note], _ backdrop: Backdrop) {
        rememberOriginal()
        let stamp = Int(Date().timeIntervalSince1970 * 1000) // new name each time: macOS caches by path
        var keep = Set<String>()
        for (i, s) in NSScreen.screens.enumerated() {
            guard let png = render(notes, backdrop, size: s.frame.size, insets: insets(s), scale: s.backingScaleFactor) else { continue }
            let url = Store.dir.appendingPathComponent("wallpaper-\(i)-\(stamp).png")
            do {
                try png.write(to: url)
                try NSWorkspace.shared.setDesktopImageURL(url, for: s, options: [:])
                keep.insert(url.lastPathComponent)
            } catch { NSLog("BlueprintNotes: wallpaper failed: \(error)") }
        }
        let old = (try? FileManager.default.contentsOfDirectory(atPath: Store.dir.path)) ?? []
        for f in old where f.hasPrefix("wallpaper-") && !keep.contains(f) {
            try? FileManager.default.removeItem(at: Store.dir.appendingPathComponent(f))
        }
    }

    private static func rememberOriginal() {
        guard UserDefaults.standard.string(forKey: originalKey) == nil,
              let s = NSScreen.main, let url = NSWorkspace.shared.desktopImageURL(for: s),
              !url.path.hasPrefix(Store.dir.path) else { return }
        UserDefaults.standard.set(url.path, forKey: originalKey)
    }

    static func restoreOriginal() {
        guard let p = UserDefaults.standard.string(forKey: originalKey) else { return }
        for s in NSScreen.screens { try? NSWorkspace.shared.setDesktopImageURL(URL(fileURLWithPath: p), for: s, options: [:]) }
    }
}

// MARK: - Drawing

private func mono(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
    .system(size: size, weight: weight, design: .monospaced)
}

private let cols = 8, rows = ["A", "B", "C", "D", "E", "F"]

/// Shared by the wallpaper renderer and the Arrange window, so both look identical.
struct BlueprintCanvas: View {
    let notes: [Note]
    let backdrop: Backdrop
    let insets: EdgeInsets // fractions of height
    var onMove: ((UUID, Double, Double) -> Void)?
    var onEdit: ((UUID) -> Void)?
    var onDelete: ((UUID) -> Void)?
    // State() used directly: the @State macro plugin ships only with Xcode, not the Command Line Tools.
    private let dragState = State<(id: UUID, offset: CGSize)?>(initialValue: nil)
    private var drag: (id: UUID, offset: CGSize)? { get { dragState.wrappedValue } nonmutating set { dragState.wrappedValue = newValue } }

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height, u = h / 100
            let outer = CGRect(x: insets.leading * h, y: insets.top * h,
                               width: w - (insets.leading + insets.trailing) * h,
                               height: h - (insets.top + insets.bottom) * h)
            let inner = outer.insetBy(dx: u * 2.4, dy: u * 2.4)
            ZStack(alignment: .topLeading) {
                if let img = backdrop.image {
                    Image(nsImage: img).resizable().scaledToFill().frame(width: w, height: h).clipped()
                    Color.black.opacity(0.35) // keeps white lines readable on bright photos
                }
                BlueprintBackground(colors: backdrop.image == nil ? backdrop.colors : nil, outer: outer, inner: inner, u: u)
                TitleBlock(count: notes.count, u: u)
                    .background(backdrop.image == nil ? Color.clear : Color.black.opacity(0.6))
                    .fixedSize()
                    .frame(width: inner.maxX, height: inner.maxY, alignment: .bottomTrailing)
                ForEach(Array(notes.enumerated()), id: \.element.id) { i, n in
                    let off = drag?.id == n.id ? drag!.offset : .zero
                    NoteBlock(note: n, number: i + 1, ref: gridRef(n, inner, w, h), u: u)
                        .background(backdrop.image == nil ? Color.clear : Color.black.opacity(0.6)) // readable over photos
                        .position(x: n.x * w + off.width, y: n.y * h + off.height)
                        .gesture(DragGesture()
                            .onChanged { drag = (n.id, $0.translation) }
                            .onEnded { v in
                                drag = nil
                                onMove?(n.id, min(max(n.x + v.translation.width / w, 0.04), 0.96),
                                        min(max(n.y + v.translation.height / h, 0.06), 0.94))
                            })
                        .onTapGesture(count: 2) { onEdit?(n.id) }
                        .contextMenu {
                            Button("Edit…") { onEdit?(n.id) }
                            Button("Delete", role: .destructive) { onDelete?(n.id) }
                        }
                        .allowsHitTesting(onMove != nil)
                }
            }
        }
    }

    private func gridRef(_ n: Note, _ inner: CGRect, _ w: CGFloat, _ h: CGFloat) -> String {
        let c = Int((n.x * w - inner.minX) / (inner.width / CGFloat(cols)))
        let r = Int((n.y * h - inner.minY) / (inner.height / CGFloat(rows.count)))
        return "\(rows[min(max(r, 0), rows.count - 1)])\(min(max(c, 0), cols - 1) + 1)"
    }
}

struct BlueprintBackground: View {
    let colors: [Color]? // nil when an image is underneath
    let outer: CGRect, inner: CGRect, u: CGFloat

    var body: some View {
        Canvas { ctx, size in
            if let colors {
                ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .radialGradient(
                    Gradient(colors: colors),
                    center: CGPoint(x: size.width * 0.5, y: size.height * 0.42),
                    startRadius: 0, endRadius: max(size.width, size.height) * 0.75))
            }

            // Graph-paper grid, every 5th line heavier.
            var minor = Path(), major = Path()
            let step = u * 2.5
            var i = 0
            for x in stride(from: inner.minX, through: inner.maxX, by: step) {
                if i % 5 == 0 { major.move(to: CGPoint(x: x, y: inner.minY)); major.addLine(to: CGPoint(x: x, y: inner.maxY)) }
                else { minor.move(to: CGPoint(x: x, y: inner.minY)); minor.addLine(to: CGPoint(x: x, y: inner.maxY)) }
                i += 1
            }
            i = 0
            for y in stride(from: inner.minY, through: inner.maxY, by: step) {
                if i % 5 == 0 { major.move(to: CGPoint(x: inner.minX, y: y)); major.addLine(to: CGPoint(x: inner.maxX, y: y)) }
                else { minor.move(to: CGPoint(x: inner.minX, y: y)); minor.addLine(to: CGPoint(x: inner.maxX, y: y)) }
                i += 1
            }
            ctx.stroke(minor, with: .color(.white.opacity(0.07)), lineWidth: max(0.5, u * 0.06))
            ctx.stroke(major, with: .color(.white.opacity(0.17)), lineWidth: max(0.75, u * 0.1))

            // Double border.
            ctx.stroke(Path(outer), with: .color(.white.opacity(0.75)), lineWidth: max(1, u * 0.14))
            ctx.stroke(Path(inner), with: .color(.white.opacity(0.85)), lineWidth: max(1, u * 0.2))

            // Zone ticks and labels: 1–8 across, A–F down.
            var ticks = Path()
            let label = { (s: String) in Text(s).font(mono(u * 1.3)).foregroundColor(.white.opacity(0.75)) }
            let cw = inner.width / CGFloat(cols), rh = inner.height / CGFloat(rows.count)
            for c in 0..<cols {
                let x = inner.minX + CGFloat(c) * cw
                if c > 0 {
                    ticks.move(to: CGPoint(x: x, y: outer.minY)); ticks.addLine(to: CGPoint(x: x, y: inner.minY))
                    ticks.move(to: CGPoint(x: x, y: inner.maxY)); ticks.addLine(to: CGPoint(x: x, y: outer.maxY))
                }
                ctx.draw(label("\(c + 1)"), at: CGPoint(x: x + cw / 2, y: (outer.minY + inner.minY) / 2))
                ctx.draw(label("\(c + 1)"), at: CGPoint(x: x + cw / 2, y: (outer.maxY + inner.maxY) / 2))
            }
            for (r, letter) in rows.enumerated() {
                let y = inner.minY + CGFloat(r) * rh
                if r > 0 {
                    ticks.move(to: CGPoint(x: outer.minX, y: y)); ticks.addLine(to: CGPoint(x: inner.minX, y: y))
                    ticks.move(to: CGPoint(x: inner.maxX, y: y)); ticks.addLine(to: CGPoint(x: outer.maxX, y: y))
                }
                ctx.draw(label(letter), at: CGPoint(x: (outer.minX + inner.minX) / 2, y: y + rh / 2))
                ctx.draw(label(letter), at: CGPoint(x: (outer.maxX + inner.maxX) / 2, y: y + rh / 2))
            }
            ctx.stroke(ticks, with: .color(.white.opacity(0.6)), lineWidth: max(0.75, u * 0.1))
        }
    }
}

struct NoteBlock: View {
    let note: Note, number: Int, ref: String, u: CGFloat

    var body: some View {
        VStack(alignment: .leading, spacing: u * 0.8) {
            HStack {
                Text(String(format: "NOTE %02d", number))
                Spacer()
                Text("ZONE \(ref)")
            }
            .font(mono(u * 1.1, .medium)).foregroundColor(.white.opacity(0.7))
            Rectangle().fill(.white.opacity(0.45)).frame(height: max(0.5, u * 0.08))
            Text(note.text)
                .font(mono(u * 1.65)).foregroundColor(.white)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(u * 1.3)
        .frame(width: u * 30, alignment: .leading)
        .background(Color.white.opacity(0.07))
        .overlay(Rectangle().stroke(.white.opacity(0.9), lineWidth: max(1, u * 0.14)))
        .overlay(CornerMarks(len: u * 1.2).stroke(.white, lineWidth: max(1, u * 0.22)))
        .contentShape(Rectangle())
    }
}

/// Little registration ticks just outside each corner of a block.
struct CornerMarks: Shape {
    let len: CGFloat
    func path(in r: CGRect) -> Path {
        var p = Path(), o = len * 0.4
        for (x, y, dx, dy) in [(r.minX, r.minY, -1.0, -1.0), (r.maxX, r.minY, 1, -1), (r.minX, r.maxY, -1, 1), (r.maxX, r.maxY, 1, 1)] {
            p.move(to: CGPoint(x: x + dx * o, y: y)); p.addLine(to: CGPoint(x: x + dx * (o + len), y: y))
            p.move(to: CGPoint(x: x, y: y + dy * o)); p.addLine(to: CGPoint(x: x, y: y + dy * (o + len)))
        }
        return p
    }
}

struct TitleBlock: View {
    let count: Int, u: CGFloat

    var body: some View {
        let line = max(0.75, u * 0.12)
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: u * 0.4) {
                Text("BLUEPRINT NOTES").font(mono(u * 2, .semibold))
                Text("Personal notes board").font(mono(u * 1.1)).opacity(0.7)
            }.padding(u * 1)
            Rectangle().frame(height: line)
            HStack(spacing: 0) {
                cell("SCALE", "1:1"); Rectangle().frame(width: line)
                cell("NOTES", String(format: "%02d", count)); Rectangle().frame(width: line)
                cell("SHEET", "1 OF 1")
            }
            Rectangle().frame(height: line)
            HStack {
                cell("UPDATED", Date().formatted(.dateTime.day().month(.abbreviated).year().hour().minute()).uppercased())
                cell("DWG NO.", "BPN-001")
            }
        }
        .foregroundColor(.white)
        .frame(width: u * 34)
        .fixedSize(horizontal: false, vertical: true) // stop divider Rectangles growing to full height
        .overlay(Rectangle().stroke(.white.opacity(0.9), lineWidth: max(1, u * 0.16)))
    }

    private func cell(_ k: String, _ v: String) -> some View {
        VStack(alignment: .leading, spacing: u * 0.2) {
            Text(k).font(mono(u * 0.85)).opacity(0.6)
            Text(v).font(mono(u * 1.1, .medium))
        }
        .padding(.horizontal, u * 1).padding(.vertical, u * 0.6)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - Windows

struct ArrangeView: View {
    @ObservedObject var store = Store.shared
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        let s = NSScreen.main ?? NSScreen.screens[0]
        BlueprintCanvas(notes: store.notes, backdrop: store.backdrop, insets: Wallpaper.insets(s),
                        onMove: store.move,
                        onEdit: { store.beginEdit($0); openWindow(id: "editor") },
                        onDelete: store.delete)
            .aspectRatio(s.frame.width / s.frame.height, contentMode: .fit)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(red: 0.03, green: 0.1, blue: 0.25))
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Text("Drag to move · double-click to edit · right-click to delete")
                        .font(.caption).foregroundStyle(.secondary)
                }
                ToolbarItem {
                    Menu { BackgroundMenu() } label: { Label("Background", systemImage: "paintpalette") }
                }
                ToolbarItem {
                    Button { store.beginEdit(nil); openWindow(id: "editor") } label: { Label("Add Note", systemImage: "plus") }
                }
            }
    }
}

struct EditorView: View {
    @ObservedObject var store = Store.shared
    @Environment(\.dismissWindow) private var dismissWindow
    private let textState = State(initialValue: "")
    private var text: String { get { textState.wrappedValue } nonmutating set { textState.wrappedValue = newValue } }

    var body: some View {
        let editing = store.editingNote
        VStack(alignment: .leading, spacing: 10) {
            Text(editing == nil ? "NEW NOTE" : "EDIT NOTE").font(mono(11, .semibold)).foregroundStyle(.secondary)
            TextEditor(text: textState.projectedValue)
                .font(mono(14))
                .scrollContentBackground(.hidden)
                .padding(8)
                .frame(minHeight: 140)
                .background(Color(red: 0.06, green: 0.22, blue: 0.52))
                .foregroundColor(.white)
                .overlay(Rectangle().stroke(.white.opacity(0.6)))
            HStack {
                if let n = editing {
                    Button("Delete", role: .destructive) { store.delete(n.id); dismissWindow(id: "editor") }
                }
                Spacer()
                Button("Cancel") { dismissWindow(id: "editor") }.keyboardShortcut(.cancelAction)
                Button(editing == nil ? "Add to Blueprint" : "Save") { store.commit(text); dismissWindow(id: "editor") }
                    .keyboardShortcut(.return, modifiers: .command)
                    .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(16)
        .frame(width: 400)
        .onAppear { text = editing?.text ?? "" }
    }
}

struct EditorHost: View {
    @ObservedObject var store = Store.shared
    var body: some View { EditorView().id(store.editSession) } // fresh text for each Add/Edit
}

struct BackgroundMenu: View {
    @ObservedObject var store = Store.shared

    var body: some View {
        ForEach(Store.themes, id: \.name) { t in pick(t.name) }
        Divider()
        if store.imagePath != nil { pick(Store.customImage) }
        Button("Choose Image…") { store.chooseImage() }
    }

    private func pick(_ name: String) -> some View {
        Toggle(name, isOn: Binding(get: { store.theme == name }, set: { _ in store.setTheme(name) }))
    }
}

struct MenuContent: View {
    @ObservedObject var store = Store.shared
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Button("Add Note…") { store.beginEdit(nil); open("editor") }.keyboardShortcut("n")
        Button("Arrange Notes…") { open("arrange") }.keyboardShortcut("a")
        if !store.notes.isEmpty {
            Divider()
            ForEach(store.notes) { n in
                Button(String(n.text.split(separator: "\n").first ?? "").prefix(40)) { store.beginEdit(n.id); open("editor") }
            }
        }
        Divider()
        Menu("Background") { BackgroundMenu() }
        Button("Redraw Blueprint") { store.save() }
        Button("Restore Original Wallpaper") { Wallpaper.restoreOriginal() }
        Divider()
        Button("Quit Blueprint Notes") { NSApp.terminate(nil) }.keyboardShortcut("q")
    }

    private func open(_ id: String) { openWindow(id: id); NSApp.activate(ignoringOtherApps: true) }
}

// MARK: - App

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ n: Notification) {
        MainActor.assumeIsolated { Store.shared.save() }
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { Store.shared.save() }
        }
    }
}

struct BlueprintNotesApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate

    var body: some Scene {
        MenuBarExtra("Blueprint Notes", systemImage: "square.grid.3x3.square") { MenuContent() }
        Window("Blueprint Notes", id: "arrange") { ArrangeView() }
            .defaultSize(width: 1100, height: 760)
        Window("Note", id: "editor") { EditorHost() }
            .windowResizability(.contentSize)
    }
}

@main enum Entry {
    static func main() {
        // Self-check: `BlueprintNotes --render out.png [theme|image path]` draws sample notes to a file without touching the wallpaper.
        if let i = CommandLine.arguments.firstIndex(of: "--render"), i + 1 < CommandLine.arguments.count {
            _ = NSApplication.shared
            MainActor.assumeIsolated {
                let sample = [Note(text: "Water the plants", x: 0.15, y: 0.22),
                              Note(text: "Weekend project\n- sketch the shelf\n- buy screws\n- measure twice", x: 0.37, y: 0.24),
                              Note(text: "Read chapter 4 before Friday", x: 0.56, y: 0.5),
                              Note(text: "Ideas are cheap. Ship something.", x: 0.2, y: 0.7)]
                let size = CGSize(width: 1512, height: 982)
                let arg = i + 2 < CommandLine.arguments.count ? CommandLine.arguments[i + 2] : "Blueprint"
                let bd = FileManager.default.fileExists(atPath: arg)
                    ? Store.backdrop(Store.customImage, image: NSImage(contentsOfFile: arg))
                    : Store.backdrop(arg, image: nil)
                let png = Wallpaper.render(sample, bd, size: size,
                                           insets: EdgeInsets(top: 0.06, leading: 0.022, bottom: 0.022, trailing: 0.022), scale: 2)
                assert(png != nil, "render failed")
                try! png!.write(to: URL(fileURLWithPath: CommandLine.arguments[i + 1]))
            }
            return
        }
        BlueprintNotesApp.main()
    }
}
