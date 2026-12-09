// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint
// Changes: Copyright (C) 2026 The herdr-mods authors
//
// The island's outline, its springs and its colours, taken from OpenBar (github.com/wrr-studio/OpenBar):
// NotchShape and NotchLayout's shoulder and radius (UI/Notch/NotchView.swift, Services/Notch/NotchSupport.swift),
// NotchMotion's springs (Services/Notch/NotchSupport.swift), the phase tints and project tag
// (UI/Notch/NotchClaudeSessionsView.swift) and the task ring's stroke (UI/Notch/NotchSessionProgress.swift).
// Cut down to what this notch draws; changes are marked "herdr-mods:".

import NotchCore
import SwiftUI

/// The island's outline hanging from the top edge: square shoulders curving in from the edge, round bottom corners.
struct IslandShape: Shape {
    var radius: CGFloat
    var animatableData: CGFloat {
        get { radius }
        set { radius = newValue }
    }

    static let shoulderMax: CGFloat = 14
    static func shoulder(height: CGFloat) -> CGFloat { min(shoulderMax, height * 0.19) }
    static func surfaceRadius(height: CGFloat) -> CGFloat { min(28, height * 0.34) }

    func path(in rect: CGRect) -> Path {
        let shoulder = min(Self.shoulder(height: rect.height), rect.width / 2)
        let rise = min(Self.shoulder(height: rect.height), rect.height / 2)
        let bottom = min(radius, rect.height / 2, (rect.width - shoulder * 2) / 2)
        let tangent: CGFloat = 0.55228475
        var path = Path()
        path.move(to: CGPoint(x: 0, y: 0))
        path.addLine(to: CGPoint(x: rect.width, y: 0))
        path.addCurve(to: CGPoint(x: rect.width - shoulder, y: rise),
                      control1: CGPoint(x: rect.width - shoulder * tangent, y: 0),
                      control2: CGPoint(x: rect.width - shoulder, y: rise * (1 - tangent)))
        path.addLine(to: CGPoint(x: rect.width - shoulder, y: rect.height - bottom))
        path.addCurve(to: CGPoint(x: rect.width - shoulder - bottom, y: rect.height),
                      control1: CGPoint(x: rect.width - shoulder, y: rect.height - bottom * (1 - tangent)),
                      control2: CGPoint(x: rect.width - shoulder - bottom * (1 - tangent), y: rect.height))
        path.addLine(to: CGPoint(x: shoulder + bottom, y: rect.height))
        path.addCurve(to: CGPoint(x: shoulder, y: rect.height - bottom),
                      control1: CGPoint(x: shoulder + bottom * (1 - tangent), y: rect.height),
                      control2: CGPoint(x: shoulder, y: rect.height - bottom * (1 - tangent)))
        path.addLine(to: CGPoint(x: shoulder, y: rise))
        path.addCurve(to: .zero,
                      control1: CGPoint(x: shoulder, y: rise * (1 - tangent)),
                      control2: CGPoint(x: shoulder * tangent, y: 0))
        path.closeSubpath()
        return path
    }
}

/// OpenBar's island springs: growing, it drops a little ahead of widening and passes its size before it settles;
/// shrinking, it never passes its target. herdr-mods: one SwiftUI spring per move instead of a spring per side.
enum Motion {
    static let grow = Animation.spring(duration: 0.44, bounce: 0.25)
    static let shrink = Animation.spring(duration: 0.30, bounce: 0)
    static let content = Animation.easeOut(duration: 0.16)
}

enum Tint {
    /// Amber while it waits on the person.
    static let waiting = Color(red: 1.0, green: 0.78, blue: 0.28)
    /// Green for a result to read.
    static let finished = Color(red: 0.36, green: 0.84, blue: 0.52)
    static let idle = Color.white.opacity(0.45)
    /// Claude's orange while it works.
    static let claude = Color(red: 0.85, green: 0.47, blue: 0.34)
    static let codex = Color(red: 0.55, green: 0.60, blue: 1.0)

    static func working(_ app: String) -> Color { app.contains("codex") ? codex : claude }

    static func lane(_ agent: Agent) -> Color {
        switch agent.lane {
        case .needsYou: return waiting
        case .working: return working(agent.app)
        case .yourTurn: return finished
        case .idle: return idle
        }
    }

    /// Hues clear of the phases' orange, amber and green.
    static let palette: [Color] = [
        Color(red: 0.42, green: 0.64, blue: 1.0), Color(red: 0.72, green: 0.55, blue: 1.0),
        Color(red: 1.0, green: 0.50, blue: 0.74), Color(red: 0.27, green: 0.82, blue: 0.84),
        Color(red: 0.62, green: 0.84, blue: 0.36), Color(red: 0.84, green: 0.68, blue: 0.52),
        Color(red: 0.38, green: 0.86, blue: 1.0), Color(red: 0.86, green: 0.78, blue: 1.0),
    ]

    /// herdr-mods: a stable hash of the name (OpenBar hashes the project folder).
    static func tag(_ name: String) -> Color {
        var h: UInt32 = 2166136261
        for b in name.utf8 { h = (h ^ UInt32(b)) &* 16777619 }
        return palette[Int(h % UInt32(palette.count))]
    }
}

/// A name in its colour, the same wherever it shows.
struct Tag: View {
    let text: String
    var color: Color? = nil
    var size: CGFloat = 10.5

    var body: some View {
        let c = color ?? Tint.tag(text)
        Text(text)
            .font(.system(size: size, weight: .semibold))
            .foregroundStyle(c)
            .lineLimit(1)
            .truncationMode(.middle)
            .padding(.horizontal, 6)
            .padding(.vertical, 1.5)
            .background(c.opacity(0.16), in: Capsule())
            .frame(maxWidth: 170, alignment: .leading)
            .fixedSize(horizontal: true, vertical: false)
    }
}

/// A ring turning while the agent works, in its colour; the track is OpenBar's task ring.
struct WorkingRing: View {
    let tint: Color
    var lineWidth: CGFloat = 2
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var turning = false

    var body: some View {
        ZStack {
            Circle().stroke(.white.opacity(0.13), style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
            Circle()
                .trim(from: 0, to: 0.28)
                .stroke(tint, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(turning ? 270 : -90))
        }
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.linear(duration: 1.1).repeatForever(autoreverses: false)) { turning = true }
        }
        .accessibilityHidden(true)
    }
}
