// SPDX-License-Identifier: GPL-3.0-or-later

import NotchCore
import SwiftUI

struct Geometry: Equatable {
    var notch: CGSize
    var hasNotch: Bool

    static let wing: CGFloat = 36
    static let openWidth: CGFloat = 560
    static let openMaxHeight: CGFloat = 560
    static let peekWidth: CGFloat = 480
    static let peekRow: CGFloat = 58

    func openHeight(_ agents: [Agent]) -> CGFloat {
        var h = notch.height + 14
        var lane: Lane?
        for a in agents {
            if a.lane != lane { h += 24; lane = a.lane }
            h += a.lane == .needsYou ? Rows.cardHeight(a) + 6 : Rows.rowHeight + 6
        }
        if agents.isEmpty { h += 60 }
        return min(Geometry.openMaxHeight, max(notch.height + 90, h))
    }

    static func wing(_ s: Summary) -> CGFloat { s.needsYou > 0 && s.working > 0 ? 64 : wing }

    func closed(_ s: Summary) -> CGSize { CGSize(width: notch.width + Geometry.wing(s) * 2, height: notch.height) }
    func peek(_ s: Summary) -> CGSize {
        CGSize(width: max(Geometry.peekWidth, closed(s).width), height: notch.height + Geometry.peekRow)
    }

    static let window = CGSize(width: openWidth + 40, height: openMaxHeight + 30)

    static func of(_ screen: NSScreen) -> Geometry {
        let top = screen.safeAreaInsets.top
        if top > 0, let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea {
            let width = screen.frame.width - left.width - right.width
            return Geometry(notch: CGSize(width: width.rounded(), height: top), hasNotch: true)
        }
        let bar = max(24, screen.frame.maxY - screen.visibleFrame.maxY)
        return Geometry(notch: CGSize(width: 190, height: bar), hasNotch: false)
    }
}

struct IslandView: View {
    @ObservedObject var island: Island
    let geometry: Geometry
    let onOpen: (String) -> Void

    var body: some View {
        let size = islandSize
        ZStack(alignment: .top) {
            IslandShape(radius: island.mode == .open ? IslandShape.surfaceRadius(height: size.height) : 8)
                .fill(Color.black)
            content
                .frame(width: size.width, height: size.height, alignment: .top)
                .clipShape(IslandShape(radius: island.mode == .open ? IslandShape.surfaceRadius(height: size.height) : 8))
        }
        .frame(width: size.width, height: size.height)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .environment(\.colorScheme, .dark)
    }

    var islandSize: CGSize {
        switch island.mode {
        case .closed: return geometry.closed(island.summary)
        case .peek: return geometry.peek(island.summary)
        case .open: return CGSize(width: Geometry.openWidth, height: openHeight)
        }
    }

    var openHeight: CGFloat { geometry.openHeight(island.agents) }

    @ViewBuilder var content: some View {
        switch island.mode {
        case .closed:
            ClosedRow(summary: island.summary, notch: geometry.notch)
                .transition(.opacity)
        case .peek(let address):
            VStack(spacing: 0) {
                ClosedRow(summary: island.summary, notch: geometry.notch)
                if let a = island.agent(address) { PeekLine(agent: a) } else { Spacer(minLength: 0) }
            }
            .transition(.opacity)
        case .open:
            OpenList(island: island, notch: geometry.notch, onOpen: onOpen)
                .transition(.opacity.animation(Motion.content.delay(0.08)))
        }
    }
}

struct ClosedRow: View {
    let summary: Summary
    let notch: CGSize

    var body: some View {
        let wing = Geometry.wing(summary)
        HStack(spacing: 0) {
            ZStack {
                if summary.needsYou > 0 {
                    NeedsYouMark(size: 15)
                } else if summary.working > 0 {
                    WorkingRing(tint: Tint.claude, lineWidth: 2).frame(width: 12, height: 12)
                } else {
                    Circle().stroke(Tint.idle, lineWidth: 1.5).frame(width: 9, height: 9)
                }
            }
            .frame(width: wing)
            Color.clear.frame(width: notch.width)
            HStack(spacing: 8) {
                if summary.needsYou > 0 {
                    Text("\(summary.needsYou)").foregroundStyle(Tint.waiting)
                }
                if summary.working > 0 {
                    HStack(spacing: 3) {
                        if summary.needsYou > 0 {
                            WorkingRing(tint: Tint.claude, lineWidth: 1.5).frame(width: 8, height: 8)
                        }
                        Text("\(summary.working)").foregroundStyle(summary.needsYou > 0 ? Tint.claude : .white.opacity(0.8))
                    }
                }
            }
            .font(.system(size: 12.5, weight: .semibold).monospacedDigit())
            .contentTransition(.numericText())
            .frame(width: wing)
        }
        .frame(height: notch.height)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(summary.needsYou) need you, \(summary.working) working")
    }
}

struct NeedsYouMark: View {
    var size: CGFloat = 14

    var body: some View {
        Text("!")
            .font(.system(size: size * 0.75, weight: .heavy))
            .foregroundStyle(Tint.waiting)
            .frame(width: size, height: size)
            .background(Tint.waiting.opacity(0.18), in: RoundedRectangle(cornerRadius: size * 0.28))
    }
}

struct PeekLine: View {
    let agent: Agent

    var body: some View {
        let ask = Ask(kind: agent.kind, message: agent.message)
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 8) {
                Text(agent.name)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                if let m = agent.machine { Tag(text: m, color: .white.opacity(0.75), size: 10) }
                Text(ask.short)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(Tint.waiting)
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            Text(ask.body)
                .font(.system(size: 12, design: ask.tool != nil ? .monospaced : .default))
                .foregroundStyle(.white.opacity(0.85))
                .lineLimit(2)
                .truncationMode(.middle)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 24)
        .padding(.top, 2)
        .frame(height: Geometry.peekRow, alignment: .top)
    }
}

enum Rows {
    static let rowHeight: CGFloat = 46

    static func cardHeight(_ a: Agent) -> CGFloat {
        let wrapped = a.message.split(separator: "\n", omittingEmptySubsequences: false).reduce(0) { $0 + $1.count / 64 + 1 }
        let lines = min(8, max(1, wrapped))
        return rowHeight + CGFloat(lines) * 15 + (a.kind == "permission" ? 50 : 30)
    }

    static func ask(_ a: Agent) -> String {
        let ask = Ask(kind: a.kind, message: a.message)
        return ask.body.isEmpty ? ask.short : "\(ask.short): \(ask.body)"
    }

    static func line(_ a: Agent) -> String {
        switch a.lane {
        case .needsYou: return Ask(kind: a.kind, message: a.message).short
        case .working: return a.message.isEmpty ? "Working" : a.message
        case .yourTurn: return a.message.isEmpty ? "Done" : "Done · \(a.message)"
        case .idle: return a.message.isEmpty ? "Idle" : a.message
        }
    }
}

struct OpenList: View {
    @ObservedObject var island: Island
    let notch: CGSize
    let onOpen: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            // Each side keeps clear of the camera, which hides whatever is drawn under it.
            let side = max(0, (Geometry.openWidth - notch.width) / 2 - IslandShape.shoulderMax - 16)
            HStack(spacing: 0) {
                Text(headline)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.85))
                    .lineLimit(1)
                    .frame(width: side, alignment: .leading)
                Color.clear.frame(width: notch.width)
                HStack(spacing: 8) {
                    ForEach(island.lostMachines, id: \.self) { m in
                        Text("\(m) offline").font(.system(size: 11)).foregroundStyle(.white.opacity(0.45))
                    }
                    if island.feedQuiet {
                        Text(quietText).font(.system(size: 11)).foregroundStyle(Tint.waiting.opacity(0.8))
                    }
                }
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(width: side, alignment: .trailing)
            }
            .frame(height: notch.height)
            .frame(maxWidth: .infinity)

            if forShot {
                rows
            } else {
                ScrollView(.vertical, showsIndicators: false) { rows }
            }
        }
        .padding(.horizontal, IslandShape.shoulderMax + 6)
    }

    @Environment(\.forShot) private var forShot

    var rows: some View {
        VStack(alignment: .leading, spacing: 6) {
            if island.agents.isEmpty {
                Text("No agents running.")
                    .font(.system(size: 12))
                    .foregroundStyle(.white.opacity(0.5))
                    .frame(maxWidth: .infinity, minHeight: 50)
            }
            ForEach(Lane.allCases, id: \.self) { lane in
                let inLane = island.agents.filter { $0.lane == lane }
                let rows = inLane.filter { $0.address == island.onTop } + inLane.filter { $0.address != island.onTop }
                if !rows.isEmpty {
                    Text(lane.title.uppercased())
                        .font(.system(size: 10, weight: .semibold))
                        .tracking(0.6)
                        .foregroundStyle(.white.opacity(0.4))
                        .padding(.leading, 6)
                        .frame(height: 18, alignment: .bottom)
                    ForEach(rows) { a in
                        AgentRow(agent: a, now: island.clock, onOpen: onOpen)
                    }
                }
            }
        }
        .padding(.bottom, 12)
    }

    var headline: String {
        let s = island.summary
        var parts: [String] = []
        if s.needsYou > 0 { parts.append("\(s.needsYou) need\(s.needsYou == 1 ? "s" : "") you") }
        parts.append("\(s.working) working")
        return parts.joined(separator: " · ")
    }

    var quietText: String {
        guard let at = island.heardAt else { return "waiting for hc" }
        return "hc quiet since \(at.formatted(date: .omitted, time: .shortened))"
    }
}

struct AgentRow: View {
    let agent: Agent
    let now: Date
    let onOpen: (String) -> Void
    @State private var hovered = false

    var body: some View {
        let tint = Tint.lane(agent)
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Badge(agent: agent)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(agent.name)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        if let m = agent.machine { Tag(text: m, color: .white.opacity(0.75), size: 10) }
                    }
                    HStack(spacing: 6) {
                        if let place = agent.place, !place.isEmpty { Tag(text: place, size: 10) }
                        Text(Rows.line(agent))
                            .font(.system(size: 11))
                            .foregroundStyle(agent.lane == .needsYou ? tint : .white.opacity(0.5))
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                }
                Spacer(minLength: 6)
                Text(age(since: agent.since, now: now.timeIntervalSince1970 * 1000))
                    .font(.system(size: 11, weight: .medium).monospacedDigit())
                    .foregroundStyle(agent.lane == .idle ? .white.opacity(0.4) : tint)
                if agent.lane == .needsYou {
                    Button { onOpen(agent.address) } label: {
                        Label("Open", systemImage: "arrow.up.forward.app")
                            .font(.system(size: 11.5, weight: .semibold))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(Tint.waiting.opacity(hovered ? 0.28 : 0.18), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(Tint.waiting)
                } else {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.white.opacity(hovered ? 0.6 : 0.25))
                }
            }
            .frame(height: Rows.rowHeight - 12)
            if agent.lane == .needsYou {
                AskBox(ask: Ask(kind: agent.kind, message: agent.message))
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(.white.opacity(hovered ? 0.09 : 0.055), in: RoundedRectangle(cornerRadius: 12))
        .overlay {
            if agent.lane == .needsYou {
                RoundedRectangle(cornerRadius: 12).stroke(Tint.waiting.opacity(0.55), lineWidth: 1)
            }
        }
        .contentShape(RoundedRectangle(cornerRadius: 12))
        .onHover { hovered = $0 }
        .onTapGesture { if agent.lane != .needsYou { onOpen(agent.address) } }
        .help(agent.lane == .needsYou ? "" : "Open in Herdr")
    }
}

struct Badge: View {
    let agent: Agent
    var size: CGFloat = 26

    var body: some View {
        let tint = Tint.lane(agent)
        ZStack {
            Circle().fill(tint.opacity(0.16))
            switch agent.lane {
            case .needsYou:
                Text("!").font(.system(size: size * 0.5, weight: .heavy)).foregroundStyle(tint)
            case .working:
                WorkingRing(tint: tint, lineWidth: 1.8).frame(width: size * 0.5, height: size * 0.5)
            case .yourTurn:
                Image(systemName: "checkmark").font(.system(size: size * 0.4, weight: .bold)).foregroundStyle(tint)
            case .idle:
                Circle().stroke(tint, lineWidth: 1.4).frame(width: size * 0.32, height: size * 0.32)
            }
        }
        .frame(width: size, height: size)
        .accessibilityLabel(agent.lane.title)
    }
}

private struct ForShotKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    /// Drawn by ImageRenderer, which leaves a ScrollView blank.
    var forShot: Bool {
        get { self[ForShotKey.self] }
        set { self[ForShotKey.self] = newValue }
    }
}

struct AskBox: View {
    let ask: Ask

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let tool = ask.tool {
                HStack(spacing: 6) {
                    Circle().fill(Tint.waiting).frame(width: 6, height: 6)
                    Text(tool).font(.system(size: 11.5, weight: .semibold)).foregroundStyle(Tint.waiting)
                }
            }
            Text(ask.body.isEmpty ? "It didn't say what it wants: open it to see." : ask.body)
                .font(.system(size: 11.5, design: ask.tool != nil ? .monospaced : .default))
                .foregroundStyle(.white.opacity(0.88))
                .lineLimit(8)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(8)
                .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 8))
        }
        .padding(.bottom, 4)
    }
}
