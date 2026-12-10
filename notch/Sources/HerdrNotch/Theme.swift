// SPDX-License-Identifier: GPL-3.0-or-later
// The notch's colours: Herdr's own theme when it has a theme file, else the black island (PRD decision D12).

import AppKit
import NotchCore
import SwiftUI

struct Palette: Equatable {
    var fill: Color
    var ink: Color
    var accent: Color
    var waiting: Color
    var working: Color
    var finished: Color
    var idle: Color
    var tags: [Color]
    var dark: Bool

    /// The black island, on a real notch and whenever Herdr's theme can't be read.
    static let island = Palette(fill: .black, ink: .white, accent: Color(red: 0.42, green: 0.64, blue: 1.0),
                                waiting: Tint.waiting, working: Tint.claude, finished: Tint.finished,
                                idle: Color.white.opacity(0.45), tags: Tint.palette, dark: true)

    init(fill: Color, ink: Color, accent: Color, waiting: Color, working: Color, finished: Color, idle: Color,
         tags: [Color], dark: Bool) {
        self.fill = fill
        self.ink = ink
        self.accent = accent
        self.waiting = waiting
        self.working = working
        self.finished = finished
        self.idle = idle
        self.tags = tags
        self.dark = dark
    }

    init(_ t: HerdrTheme) {
        let c = { (name: String, fallback: Color) -> Color in t.colors[name].map(Color.init) ?? fallback }
        let base = Palette.island
        fill = c("chrome", t.background.map(Color.init) ?? base.fill)
        ink = c("foreground", t.foreground.map(Color.init) ?? base.ink)
        accent = c("accent", base.accent)
        waiting = c("blocked", base.waiting)
        working = c("working", base.working)
        finished = c("done", base.finished)
        idle = c("idle", base.idle)
        // The terminal's six hues, normal then bright, for project tags.
        let hues = [1, 2, 3, 4, 5, 6, 9, 10, 11, 12, 13, 14].compactMap { $0 < t.ansi.count ? Color(t.ansi[$0]) : nil }
        tags = hues.isEmpty ? base.tags : hues
        dark = t.isDark
    }

    func lane(_ agent: Agent) -> Color {
        switch agent.lane {
        case .needsYou: return waiting
        case .working: return agent.app.contains("codex") ? Tint.codex : working
        case .yourTurn: return finished
        case .idle: return idle
        }
    }

    func tag(_ name: String) -> Color { tags[Tint.hash(name) % tags.count] }
}

/// The island in Herdr's colours; closed or peeking over a real notch it stays black, to hide the camera.
struct ThemedIsland: View {
    @ObservedObject var island: Island
    @ObservedObject var theme: Theme
    let geometry: Geometry
    let onOpen: (String) -> Void

    var body: some View {
        IslandView(island: island, geometry: geometry, onOpen: onOpen)
            .environment(\.palette, geometry.hasNotch && island.mode != .open ? .island : theme.palette)
    }
}

extension Color {
    init(_ c: HerdrTheme.RGB) { self.init(red: c.r, green: c.g, blue: c.b) }
}

private struct PaletteKey: EnvironmentKey {
    static let defaultValue = Palette.island
}

extension EnvironmentValues {
    var palette: Palette {
        get { self[PaletteKey.self] }
        set { self[PaletteKey.self] = newValue }
    }
}

/// Follows Herdr's settings folder: which theme it shows, and that theme's colours.
@MainActor
final class Theme: ObservableObject {
    @Published private(set) var palette = Palette.island
    private let home: URL
    private var stamp = ""
    private var timer: Timer?

    init(home: URL = Theme.herdrHome) {
        self.home = home
    }

    /// A fixed palette, for screenshots.
    init(palette: Palette) {
        home = URL(fileURLWithPath: "/nonexistent")
        self.palette = palette
    }

    nonisolated static var herdrHome: URL {
        if let h = ProcessInfo.processInfo.environment["HERDR_APP_HOME"] { return URL(fileURLWithPath: h) }
        return FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".config/herdr-app")
    }

    func start() {
        load()
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.load() }
        }
    }

    /// Re-reads only when the settings, the chosen theme file or the Mac's appearance changed.
    private func load() {
        let settingsURL = home.appendingPathComponent("settings.json")
        let macIsDark = NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        guard let settings = try? Data(contentsOf: settingsURL),
              let name = HerdrTheme.chosen(settings: settings, macIsDark: macIsDark) else {
            set(.island, stamp: "none")
            return
        }
        let themeURL = home.appendingPathComponent("themes/\(name).json")
        let now = "\(modified(settingsURL))|\(name)|\(modified(themeURL))"
        guard now != stamp else { return }
        if let data = try? Data(contentsOf: themeURL), let theme = HerdrTheme.parse(name: name, data: data) {
            set(Palette(theme), stamp: now)
            log("look: Herdr's theme \(name)")
        } else {
            set(.island, stamp: now)
            log("look: Herdr's theme \(name) has no file here, so the black island")
        }
    }

    private func set(_ p: Palette, stamp: String) {
        self.stamp = stamp
        if palette != p { palette = p }
    }

    private func modified(_ url: URL) -> Double {
        let date = (try? FileManager.default.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date
        return date?.timeIntervalSince1970 ?? 0
    }
}
