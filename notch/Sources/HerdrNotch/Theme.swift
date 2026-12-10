// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import NotchCore
import SwiftUI

struct Palette: Equatable {
    var fill: Color
    var inkColor: Color
    var accent: Color
    var waiting: Color
    /// Text drawn on a waiting-coloured badge.
    var onWaiting: Color
    var working: Color
    var codex: Color
    var finished: Color
    var idle: Color
    var tags: [Color]
    var dark: Bool

    static let island = Palette(fill: .black, inkColor: .white, accent: Color(red: 0.42, green: 0.64, blue: 1.0),
                                waiting: Tint.waiting, onWaiting: .black, working: Tint.claude, codex: Tint.codex,
                                finished: Tint.finished, idle: Color.white.opacity(0.45), tags: Tint.palette,
                                dark: true)

    init(fill: Color, inkColor: Color, accent: Color, waiting: Color, onWaiting: Color, working: Color, codex: Color,
         finished: Color, idle: Color, tags: [Color], dark: Bool) {
        self.fill = fill
        self.inkColor = inkColor
        self.accent = accent
        self.waiting = waiting
        self.onWaiting = onWaiting
        self.working = working
        self.codex = codex
        self.finished = finished
        self.idle = idle
        self.tags = tags
        self.dark = dark
    }

    init(_ t: HerdrTheme) {
        dark = t.isDark
        // A colour the theme leaves out falls back to its terminal palette, then to one that suits its brightness.
        let ansi = { (i: Int) -> HerdrTheme.RGB? in i < t.ansi.count ? t.ansi[i] : nil }
        let rgb = { (name: String, i: Int?, light: HerdrTheme.RGB, dark: HerdrTheme.RGB) -> HerdrTheme.RGB in
            t.colors[name] ?? i.flatMap(ansi) ?? (t.isDark ? dark : light)
        }
        let ink = t.colors["foreground"] ?? t.foreground ?? HerdrTheme.RGB(hex: t.isDark ? "#ffffff" : "#1c1c1c")!
        let blocked = rgb("blocked", 1, HerdrTheme.RGB(hex: "#a3123f")!, HerdrTheme.RGB(hex: "#ffc747")!)
        fill = Color(t.colors["chrome"] ?? t.background ?? HerdrTheme.RGB(hex: t.isDark ? "#000000" : "#f2f2f2")!)
        inkColor = Color(ink)
        accent = Color(rgb("accent", 4, HerdrTheme.RGB(hex: "#0f5499")!, HerdrTheme.RGB(hex: "#6ba3ff")!))
        waiting = Color(blocked)
        onWaiting = blocked.luminance < 0.5 ? .white : .black
        working = Color(rgb("working", 3, HerdrTheme.RGB(hex: "#7a4a15")!, HerdrTheme.RGB(hex: "#d97857")!))
        codex = accent
        finished = Color(rgb("done", 2, HerdrTheme.RGB(hex: "#0a5c64")!, HerdrTheme.RGB(hex: "#5cd685")!))
        idle = Color(t.colors["idle"] ?? t.colors["dim"] ?? ink).opacity(t.colors["idle"] == nil ? 0.6 : 1)
        // Bright terminal hues are only legible on a dark page.
        let picks = t.isDark ? [1, 2, 3, 4, 5, 6, 9, 10, 11, 12, 13, 14] : [1, 2, 3, 4, 5, 6]
        let hues = picks.compactMap(ansi).map(Color.init)
        tags = hues.isEmpty ? Tint.palette : hues
    }

    /// Text and strokes at a strength tuned on the black island; on a light page dark ink reads weaker, so it is
    /// drawn stronger there. Fills (under 0.2) keep their strength.
    func ink(_ strength: Double) -> Color {
        inkColor.opacity(dark || strength < 0.2 ? strength : 0.35 + strength * 0.65)
    }

    var ink: Color { inkColor }

    func lane(_ agent: Agent) -> Color {
        switch agent.lane {
        case .needsYou: return waiting
        case .working: return agent.app.contains("codex") ? codex : working
        case .yourTurn: return finished
        case .idle: return idle
        }
    }

    func tag(_ name: String) -> Color { tags[Tint.hash(name) % tags.count] }
}

/// Closed or peeking over a real notch the island stays black, to hide the camera.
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

    private var settingsStamp = ""
    private var chosen: String?

    private func load() {
        let settingsURL = home.appendingPathComponent("settings.json")
        let macIsDark = NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let seen = "\(modified(settingsURL))|\(macIsDark)"
        if seen != settingsStamp {
            settingsStamp = seen
            chosen = (try? Data(contentsOf: settingsURL)).flatMap { HerdrTheme.chosen(settings: $0, macIsDark: macIsDark) }
        }
        guard let name = chosen else {
            if stamp != "none" { log("look: Herdr's settings name no theme, so the black island") }
            set(.island, stamp: "none")
            return
        }
        let themeURL = home.appendingPathComponent("themes/\(name).json")
        let now = "\(seen)|\(name)|\(modified(themeURL))"
        guard now != stamp else { return }
        guard let data = try? Data(contentsOf: themeURL) else {
            set(.island, stamp: now)
            log("look: Herdr's theme \(name) is built in, with no colours file, so the black island")
            return
        }
        guard let theme = HerdrTheme.parse(name: name, data: data) else {
            // Herdr may be part-way through writing it: keep the look until it reads whole.
            log("look: Herdr's theme \(name) doesn't read yet; keeping the last look")
            return
        }
        set(Palette(theme), stamp: now)
        log("look: Herdr's theme \(name)")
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
