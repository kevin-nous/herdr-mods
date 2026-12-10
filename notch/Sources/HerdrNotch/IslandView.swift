// SPDX-License-Identifier: GPL-3.0-or-later

import NotchCore
import SwiftUI

struct Geometry: Equatable {
    var notch: CGSize
    var hasNotch: Bool
    var screen = CGSize(width: 1440, height: 900)

    static let wing: CGFloat = 36
    static let openWidth: CGFloat = 560
    static let openMaxHeight: CGFloat = 680
    static let peekWidth: CGFloat = 480
    static let peekRow: CGFloat = 58

    func openHeight(_ agents: [Agent], _ prompts: [String: Prompt] = [:], replyingTo: String? = nil,
                    notices: Int = 0) -> CGFloat {
        var h = notch.height + 14 + CGFloat(notices) * 58
        var lane: Lane?
        for a in agents {
            if a.lane != lane { h += 24; lane = a.lane }
            h += a.lane == .needsYou ? Rows.cardHeight(a, prompts[a.address]) + 6 : Rows.rowHeight + 6
            if a.address == replyingTo { h += 64 }
        }
        if agents.isEmpty { h += 60 }
        return min(Geometry.openMaxHeight, max(notch.height + 90, h))
    }

    static func wing(_ s: Summary) -> CGFloat { s.needsYou > 0 && s.working > 0 ? 64 : wing }

    func closed(_ s: Summary) -> CGSize { CGSize(width: notch.width + Geometry.wing(s) * 2, height: notch.height) }
    func peek(_ s: Summary) -> CGSize {
        CGSize(width: max(Geometry.peekWidth, closed(s).width), height: notch.height + Geometry.peekRow)
    }

    /// The open island while it shows a pane live, as big as the screen comfortably allows.
    var live: CGSize { CGSize(width: min(1280, screen.width - 160), height: min(920, screen.height - 60)) }
    var window: CGSize { CGSize(width: max(Geometry.openWidth, live.width) + 40, height: max(Geometry.openMaxHeight, live.height) + 30) }

    static func of(_ screen: NSScreen) -> Geometry {
        let top = screen.safeAreaInsets.top
        if top > 0, let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea {
            let width = screen.frame.width - left.width - right.width
            return Geometry(notch: CGSize(width: width.rounded(), height: top), hasNotch: true, screen: screen.frame.size)
        }
        let bar = max(24, screen.frame.maxY - screen.visibleFrame.maxY)
        return Geometry(notch: CGSize(width: 190, height: bar), hasNotch: false, screen: screen.frame.size)
    }
}

struct IslandView: View {
    @Environment(\.palette) private var p
    @ObservedObject var island: Island
    let geometry: Geometry
    let onOpen: (String) -> Void

    var body: some View {
        let size = islandSize
        ZStack(alignment: .top) {
            IslandShape(radius: island.mode == .open ? IslandShape.surfaceRadius(height: size.height) : 8)
                .fill(p.fill)
            content
                .frame(width: size.width, height: size.height, alignment: .top)
                .clipShape(IslandShape(radius: island.mode == .open ? IslandShape.surfaceRadius(height: size.height) : 8))
        }
        .frame(width: size.width, height: size.height)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .environment(\.colorScheme, p.dark ? .dark : .light)
    }

    var islandSize: CGSize {
        switch island.mode {
        case .closed: return geometry.closed(island.summary)
        case .peek: return geometry.peek(island.summary)
        case .open where island.watching != nil: return geometry.live
        case .open: return CGSize(width: Geometry.openWidth, height: openHeight)
        }
    }

    var openHeight: CGFloat {
        return geometry.openHeight(island.agents, island.prompts, replyingTo: island.replyingTo,
                            notices: island.recentNotices.count)
    }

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
            if let w = island.watching {
                LivePanel(island: island, address: w, notch: geometry.notch, width: geometry.live.width, onOpen: onOpen)
                    .transition(.identity)
            } else {
                OpenList(island: island, notch: geometry.notch, onOpen: onOpen)
                    .transition(.opacity.animation(Motion.content.delay(0.08)))
            }
        }
    }
}

struct ClosedRow: View {
    @Environment(\.palette) private var p
    let summary: Summary
    let notch: CGSize

    var body: some View {
        let wing = Geometry.wing(summary)
        HStack(spacing: 0) {
            ZStack {
                if summary.needsYou > 0 {
                    NeedsYouMark(size: 15)
                } else if summary.working > 0 {
                    WorkingRing(tint: p.working, lineWidth: 2).frame(width: 12, height: 12)
                } else {
                    Circle().stroke(p.idle, lineWidth: 1.5).frame(width: 9, height: 9)
                }
            }
            .frame(width: wing)
            Color.clear.frame(width: notch.width)
            HStack(spacing: 8) {
                if summary.needsYou > 0 {
                    Text("\(summary.needsYou)").foregroundStyle(p.waiting)
                }
                if summary.working > 0 {
                    HStack(spacing: 3) {
                        if summary.needsYou > 0 {
                            WorkingRing(tint: p.working, lineWidth: 1.5).frame(width: 8, height: 8)
                        }
                        Text("\(summary.working)").foregroundStyle(summary.needsYou > 0 ? p.working : p.ink(0.8))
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
    @Environment(\.palette) private var p
    var size: CGFloat = 14

    var body: some View {
        Text("!")
            .font(.system(size: size * 0.75, weight: .heavy))
            .foregroundStyle(p.waiting)
            .frame(width: size, height: size)
            .background(p.waiting.opacity(0.18), in: RoundedRectangle(cornerRadius: size * 0.28))
    }
}

struct PeekLine: View {
    @Environment(\.palette) private var p
    let agent: Agent

    var body: some View {
        let ask = Ask(kind: agent.kind, message: agent.message)
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 8) {
                Text(agent.name)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(p.ink)
                    .lineLimit(1)
                if let m = agent.machine { Tag(text: m, color: p.ink(0.75), size: 10) }
                Text(ask.short)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(p.waiting)
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            Text(ask.body)
                .font(.system(size: 12, design: ask.tool != nil ? .monospaced : .default))
                .foregroundStyle(p.ink(0.85))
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

    static func cardHeight(_ a: Agent, _ prompt: Prompt?) -> CGFloat {
        let text = shownAsk(a, prompt).body
        let wrapped = text.split(separator: "\n", omittingEmptySubsequences: false).reduce(0) { $0 + $1.count / 64 + 1 }
        let lines = min(8, max(1, wrapped))
        var h = rowHeight + CGFloat(lines) * 15 + (a.kind == "permission" ? 50 : 30)
        if let prompt, AskCard.answerable(a, prompt) {
            if prompt.header != nil { h += 18 }
            for (i, c) in prompt.choices.enumerated() where i != prompt.typeOwn {
                h += c.detail == nil || c.detail == c.label ? 30 : 44
            }
            if AskCard.takesReply(a, prompt) { h += 40 }
            h += 22
        } else {
            h += 20
        }
        return h
    }

    /// On a card, the screen's own text when it was read: hc's message for a permission can be cut short.
    static func shownAsk(_ a: Agent, _ prompt: Prompt?) -> Ask {
        guard let prompt else { return Ask(kind: a.kind, message: a.message) }
        if a.kind != "permission" { return Ask(kind: a.kind, message: prompt.title) }
        guard let body = prompt.body else { return Ask(kind: a.kind, message: a.message) }
        let tool = Ask(kind: a.kind, message: a.message).tool
        return Ask(kind: a.kind, message: tool.map { "approve \($0): \(body)" } ?? body)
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
    @Environment(\.palette) private var p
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
                    .foregroundStyle(p.ink(0.85))
                    .lineLimit(1)
                    .frame(width: side, alignment: .leading)
                Color.clear.frame(width: notch.width)
                HStack(spacing: 8) {
                    ForEach(island.lostMachines, id: \.self) { m in
                        Text("\(m) offline").font(.system(size: 11)).foregroundStyle(p.ink(0.45))
                    }
                    if island.feedQuiet {
                        Text(quietText).font(.system(size: 11)).foregroundStyle(p.waiting.opacity(0.8))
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
            ForEach(island.recentNotices) { n in
                Text("\(n.at.formatted(date: .omitted, time: .shortened))  \(n.text)")
                    .font(.system(size: 11.5))
                    .foregroundStyle(p.waiting)
                    .lineLimit(3)
                    .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
                    .padding(.horizontal, 10)
                    .background(p.waiting.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
            }
            if island.agents.isEmpty {
                Text("No agents running.")
                    .font(.system(size: 12))
                    .foregroundStyle(p.ink(0.5))
                    .frame(maxWidth: .infinity, minHeight: 50)
            }
            ForEach(Lane.allCases, id: \.self) { lane in
                let inLane = island.agents.filter { $0.lane == lane }
                let rows = inLane.filter { $0.address == island.onTop } + inLane.filter { $0.address != island.onTop }
                if !rows.isEmpty {
                    Text(lane.title.uppercased())
                        .font(.system(size: 10, weight: .semibold))
                        .tracking(0.6)
                        .foregroundStyle(p.ink(0.4))
                        .padding(.leading, 6)
                        .frame(height: 18, alignment: .bottom)
                    ForEach(rows) { a in
                        AgentRow(agent: a, now: island.clock, island: island, onOpen: onOpen)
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
    @Environment(\.palette) private var p
    let agent: Agent
    let now: Date
    @ObservedObject var island: Island
    let onOpen: (String) -> Void
    @State private var hovered = false

    var body: some View {
        let tint = p.lane(agent)
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Badge(agent: agent)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(agent.name)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(p.ink)
                            .lineLimit(1)
                        if let m = agent.machine { Tag(text: m, color: p.ink(0.75), size: 10) }
                    }
                    HStack(spacing: 6) {
                        if let place = agent.place, !place.isEmpty { Tag(text: place, size: 10) }
                        Text(Rows.line(agent))
                            .font(.system(size: 11))
                            .foregroundStyle(agent.lane == .needsYou ? tint : p.ink(0.5))
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                }
                Spacer(minLength: 6)
                Text(age(since: agent.since, now: now.timeIntervalSince1970 * 1000))
                    .font(.system(size: 11, weight: .medium).monospacedDigit())
                    .foregroundStyle(agent.lane == .idle ? p.ink(0.4) : tint)
                Button { island.watch(agent.address) } label: {
                    Image(systemName: "terminal")
                        .font(.system(size: 11, weight: .semibold))
                        .frame(width: 22, height: 20)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(p.ink(hovered ? 0.75 : 0.45))
                .help("Watch live and type here")
                if agent.lane == .needsYou {
                    Button { onOpen(agent.address) } label: {
                        Label("Open", systemImage: "arrow.up.forward.app")
                            .font(.system(size: 11.5, weight: .semibold))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(p.ink(hovered ? 0.14 : 0.08), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(p.ink(0.75))
                } else if agent.lane == .yourTurn {
                    Button { onOpen(agent.address) } label: {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 10, weight: .semibold))
                            .frame(width: 18, height: 18)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(p.ink(hovered ? 0.6 : 0.25))
                    .help("Open in Herdr")
                } else {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(p.ink(hovered ? 0.6 : 0.25))
                }
            }
            .frame(height: Rows.rowHeight - 12)
            if agent.lane == .needsYou {
                AskCard(agent: agent, island: island)
            }
            if agent.lane == .yourTurn, island.replyingTo == agent.address {
                MessageBox(agent: agent, island: island)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(p.ink(hovered ? 0.09 : 0.055), in: RoundedRectangle(cornerRadius: 12))
        .overlay {
            if agent.lane == .needsYou {
                RoundedRectangle(cornerRadius: 12).stroke(p.waiting.opacity(0.55), lineWidth: 1)
            }
        }
        .contentShape(RoundedRectangle(cornerRadius: 12))
        .onHover { hovered = $0 }
        .onTapGesture {
            switch agent.lane {
            case .needsYou: break
            case .yourTurn: island.replyingTo = agent.address
            default: island.watch(agent.address)
            }
        }
        .help(agent.lane == .needsYou ? "" : agent.lane == .yourTurn ? "Reply" : "Watch live")
    }
}

struct Badge: View {
    @Environment(\.palette) private var p
    let agent: Agent
    var size: CGFloat = 26

    var body: some View {
        let tint = p.lane(agent)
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
    @Environment(\.palette) private var p
    let ask: Ask
    var header: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let header {
                Text(header).font(.system(size: 11, weight: .semibold)).foregroundStyle(p.waiting)
            }
            if let tool = ask.tool {
                HStack(spacing: 6) {
                    Circle().fill(p.waiting).frame(width: 6, height: 6)
                    Text(tool).font(.system(size: 11.5, weight: .semibold)).foregroundStyle(p.waiting)
                }
            }
            Text(ask.body.isEmpty ? "It didn't say what it wants: open it to see." : ask.body)
                .font(.system(size: 11.5, design: ask.tool != nil ? .monospaced : .default))
                .foregroundStyle(p.ink(0.88))
                .lineLimit(8)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 2)
        }
        .padding(.bottom, 4)
    }
}

struct AskCard: View {
    @Environment(\.palette) private var p
    let agent: Agent
    @ObservedObject var island: Island
    @State private var text = ""
    @FocusState private var focused: Bool
    @Environment(\.forShot) private var forShot

    static func answerable(_ a: Agent, _ p: Prompt) -> Bool { a.kind != "auth" && !p.isPlan }

    static func takesReply(_ a: Agent, _ p: Prompt) -> Bool {
        p.typeOwn != nil || (a.kind == "permission" && p.numbered)
    }

    var body: some View {
        let prompt = island.prompts[agent.address]
        let progress = island.progress[agent.address]
        let busy = progress == .sending
        VStack(alignment: .leading, spacing: 6) {
            AskBox(ask: Rows.shownAsk(agent, prompt), header: agent.kind == "permission" ? nil : prompt?.header)
            if let prompt, Self.answerable(agent, prompt) {
                VStack(spacing: 4) {
                    ForEach(Array(prompt.choices.enumerated()), id: \.offset) { i, c in
                        if i != prompt.typeOwn {
                            ChoiceButton(choice: c, first: i == 0, busy: busy) { island.choose(agent, i) }
                        }
                    }
                }
                if Self.takesReply(agent, prompt) {
                    let hint = prompt.typeOwn != nil ? "Type your own answer" : "No, and tell it what to do instead"
                    HStack(spacing: 6) {
                        Group {
                            if forShot {
                                Text(hint).foregroundStyle(p.ink(0.35)).frame(maxWidth: .infinity, alignment: .leading)
                            } else {
                                TextField(hint, text: $text, axis: .vertical)
                                    .textFieldStyle(.plain)
                                    .lineLimit(1...4)
                                    .focused($focused)
                                    .onSubmit(send)
                            }
                        }
                            .font(.system(size: 12))
                            .padding(.horizontal, 9)
                            .padding(.vertical, 6)
                            .background(p.ink(0.07), in: RoundedRectangle(cornerRadius: 8))
                            .overlay(RoundedRectangle(cornerRadius: 8).stroke(p.ink(focused ? 0.3 : 0.1), lineWidth: 1))
                        Button(action: send) {
                            Image(systemName: "arrow.up.circle.fill").font(.system(size: 20))
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(text.isEmpty || busy ? p.ink(0.25) : p.waiting)
                        .disabled(text.isEmpty || busy)
                        .help("Send")
                    }
                    .onChange(of: focused) { _, f in island.typing = f }
                    .disabled(busy)
                    .opacity(busy ? p.busy : 1)
                }
            } else {
                Text(agent.kind == "auth" ? "It needs a sign-in: open it to do that."
                     : prompt?.isPlan == true ? "A plan to approve: open it to read it all." : "Open it to answer this one.")
                    .font(.system(size: 11))
                    .foregroundStyle(p.ink(0.5))
            }
            ProgressLine(progress: progress)
        }
        .padding(.bottom, 4)
    }

    private func send() {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        island.reply(agent, text)
        text = ""
        focused = false
    }
}

struct ChoiceButton: View {
    @Environment(\.palette) private var p
    let choice: Choice
    let first: Bool
    let busy: Bool
    let action: () -> Void
    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                if let n = choice.number {
                    Text("\(n)")
                        .font(.system(size: 10.5, weight: .bold).monospacedDigit())
                        .foregroundStyle(first ? p.onWaiting : p.waiting)
                        .frame(width: 16, height: 16)
                        .background(first ? p.waiting : p.waiting.opacity(0.16), in: RoundedRectangle(cornerRadius: 4))
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text(choice.label)
                        .font(.system(size: 12, weight: first ? .semibold : .medium))
                        .foregroundStyle(p.ink(0.92))
                        .lineLimit(2)
                    if let d = choice.detail, d != choice.label {
                        Text(d).font(.system(size: 10.5)).foregroundStyle(p.ink(0.45)).lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(p.ink(hovered && !busy ? 0.12 : 0.05), in: RoundedRectangle(cornerRadius: 8))
            .contentShape(RoundedRectangle(cornerRadius: 8))
        }
        .buttonStyle(.plain)
        .disabled(busy)
        .opacity(busy ? p.busy : 1)
        .onHover { hovered = $0 }
    }
}

struct ProgressLine: View {
    @Environment(\.palette) private var p
    let progress: Progress?
    var done = "Answered"
    @Environment(\.forShot) private var forShot

    var body: some View {
        HStack(spacing: 6) {
            switch progress {
            case .sending:
                if forShot {
                    WorkingRing(tint: p.ink(0.6), lineWidth: 1.5).frame(width: 10, height: 10)
                } else {
                    ProgressView().controlSize(.mini)
                }
                Text("Sending…").foregroundStyle(p.ink(0.6))
            case .sent:
                Image(systemName: "checkmark.circle.fill").foregroundStyle(p.finished)
                Text(done).foregroundStyle(p.finished)
            case .note(let n):
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(p.waiting)
                Text(n).foregroundStyle(p.waiting.opacity(0.9)).lineLimit(2)
            case nil:
                EmptyView()
            }
        }
        .font(.system(size: 11))
        .frame(minHeight: progress == nil ? 0 : 16)
    }
}

struct MessageBox: View {
    @Environment(\.palette) private var p
    let agent: Agent
    @ObservedObject var island: Island
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        let busy = island.progress[agent.address] == .sending
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                TextField("Message \(agent.name)", text: $text, axis: .vertical)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12))
                    .lineLimit(1...4)
                    .focused($focused)
                    .onSubmit(send)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 6)
                    .background(p.ink(0.07), in: RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(p.ink(focused ? 0.3 : 0.1), lineWidth: 1))
                Button(action: send) {
                    Image(systemName: "arrow.up.circle.fill").font(.system(size: 20))
                }
                .buttonStyle(.plain)
                .foregroundStyle(text.isEmpty || busy ? p.ink(0.25) : p.finished)
                .disabled(text.isEmpty || busy)
                .help("Send")
            }
            ProgressLine(progress: island.progress[agent.address], done: "Sent")
        }
        .onAppear { focused = true }
        .onChange(of: focused) { _, f in island.typing = f }
        .onChange(of: island.progress[agent.address]) { _, p in if p == .sent { text = "" } }
    }

    private func send() {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        island.message(agent, text)
    }
}
