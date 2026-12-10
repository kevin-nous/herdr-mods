// SPDX-License-Identifier: GPL-3.0-or-later
// Herdr's settings.json picks a theme for light and for dark; themes/<name>.json holds its colours.

import Foundation

public struct HerdrTheme: Equatable, Sendable {
    public struct RGB: Equatable, Sendable {
        public let r: Double, g: Double, b: Double

        public init?(hex: String) {
            var s = hex.trimmingCharacters(in: .whitespaces)
            if s.hasPrefix("#") { s.removeFirst() }
            guard s.count == 6 || s.count == 8, let v = UInt32(s.prefix(6), radix: 16) else { return nil }
            r = Double((v >> 16) & 0xff) / 255
            g = Double((v >> 8) & 0xff) / 255
            b = Double(v & 0xff) / 255
        }

        public var luminance: Double { 0.2126 * r + 0.7152 * g + 0.0722 * b }

        public var wantsWhiteText: Bool { luminance < 0.5 }

        public init(r: Double, g: Double, b: Double) {
            self.r = r
            self.g = g
            self.b = b
        }
    }

    public let name: String
    /// The app's colours by Herdr's names: canvas, chrome, surface, border, foreground, muted, accent,
    /// working, blocked, done, idle and the rest.
    public let colors: [String: RGB]
    public let ansi: [RGB]
    public let background: RGB?
    public let foreground: RGB?

    public var isDark: Bool { (colors["chrome"] ?? background)?.luminance ?? 0 < 0.5 }

    /// A colour by Herdr's name, else the terminal colour at `ansi`, else one that suits the theme's brightness.
    public func color(_ name: String, ansi index: Int?, light: String, dark: String) -> RGB {
        if let c = colors[name] { return c }
        if let i = index, i < ansi.count { return ansi[i] }
        return RGB(hex: isDark ? dark : light)!
    }

    /// The terminal hues for project tags: on a light page, not the bright ones (too pale) nor red (ft-salmon's
    /// needs-you colour is its terminal red).
    public var tagHues: [RGB] {
        (isDark ? [1, 2, 3, 4, 5, 6, 9, 10, 11, 12, 13, 14] : [2, 3, 4, 5, 6]).compactMap { $0 < ansi.count ? ansi[$0] : nil }
    }

    /// Text strength tuned for white on black, made stronger for dark ink on a light page; fills (under 0.2) stay.
    public static func strength(_ s: Double, dark: Bool) -> Double { dark || s < 0.2 ? s : 0.35 + s * 0.65 }

    /// The theme Herdr shows: its appearance setting is "light", "dark" or "system" (the Mac's).
    public static func chosen(settings: Data, macIsDark: Bool) -> String? {
        guard let s = try? JSONSerialization.jsonObject(with: settings) as? [String: Any],
              let themes = s["theme"] as? [String: Any] else { return nil }
        let appearance = s["appearance"] as? String ?? "system"
        let dark = appearance == "dark" || (appearance != "light" && macIsDark)
        return themes[dark ? "dark" : "light"] as? String
    }

    /// Herdr's terminal text: 14 pt times the person's zoom (`herdr-app status` shows 19.6 at zoom 1.4).
    public static func terminalFontSize(settings: Data) -> Double {
        let s = (try? JSONSerialization.jsonObject(with: settings)) as? [String: Any]
        let zoom = (s?["zoom"] as? Double).map { min(3, max(0.5, $0)) } ?? 1
        return (14 * zoom * 10).rounded() / 10
    }

    public static func parse(name: String, data: Data) -> HerdrTheme? {
        guard let t = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        var colors: [String: RGB] = [:]
        for (k, v) in t["colors"] as? [String: Any] ?? [:] {
            if let hex = v as? String, let c = RGB(hex: hex) { colors[k] = c }
        }
        let ansi = (t["ansi"] as? [Any] ?? []).compactMap { ($0 as? String).flatMap(RGB.init(hex:)) }
        let background = (t["background"] as? String).flatMap(RGB.init(hex:))
        let foreground = (t["foreground"] as? String).flatMap(RGB.init(hex:))
        guard !colors.isEmpty || background != nil else { return nil }
        return HerdrTheme(name: name, colors: colors, ansi: ansi, background: background, foreground: foreground)
    }
}
