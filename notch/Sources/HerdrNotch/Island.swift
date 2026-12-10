// SPDX-License-Identifier: GPL-3.0-or-later
// What the island shows, and when (PRD rules 1, 6 to 8, 15).

import AppKit
import NotchCore
import SwiftUI

enum Mode: Equatable {
    case closed
    case peek(String)
    case open
}

@MainActor
final class Island: ObservableObject {
    @Published private(set) var agents: [Agent] = []
    @Published private(set) var summary = Summary(needsYou: 0, working: 0)
    @Published private(set) var mode: Mode = .closed
    @Published private(set) var herdrInFront = false
    @Published private(set) var lostMachines: [String] = []
    @Published private(set) var heardAt: Date?
    @Published private(set) var feedDown = false
    @Published private(set) var onTop: String?
    @Published private(set) var clock = Date()
    @Published private(set) var prompts: [String: Prompt] = [:]
    @Published private(set) var progress: [String: Progress] = [:]
    @Published var typing = false
    @Published var replyingTo: String?
    @Published private(set) var watching: String? {
        didSet { if oldValue != nil, watching != oldValue { LiveTerminal.Coordinator.detachAll() } }
    }
    struct Notice: Identifiable, Equatable {
        let id = UUID()
        let at: Date
        let text: String
    }

    @Published private(set) var notices: [Notice] = []
    /// Notes from the last quarter of an hour.
    var recentNotices: [Notice] { notices.filter { clock.timeIntervalSince($0.at) < 15 * 60 } }

    var holding: Bool { typing || watching != nil || progress.values.contains(.sending) }

    private var board = Board()
    private var feed: Feed?
    private var seenAsks: Set<String> = []
    private var seeded = false
    private var peekEnds: DispatchWorkItem?
    private var readAt: [String: String] = [:]
    private var promptFor: [String: String] = [:]
    private var timing: [String: (status: String, at: Date, tries: Int)] = [:]
    /// The ask (address@since) and dialog each progress line belongs to.
    private var progressFor: [String: (String, Prompt?)] = [:]
    private var refresher: Task<Void, Never>?
    private var reading: Set<String> = []
    private let fixture: [String]?

    init(fixture: [String]? = nil) {
        self.fixture = fixture
    }

    func start() {
        if let fixture {
            for line in fixture { take(line) }
        } else {
            feed = Feed(onLine: { [weak self] in self?.take($0) },
                        onRestart: { [weak self] in self?.feedDown = true; log("hc events ended; starting it again") })
            feed?.start()
            Task { await self.pollMachines() }
        }
        let ws = NSWorkspace.shared.notificationCenter
        ws.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] n in
            let app = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            MainActor.assumeIsolated { self?.frontChanged(app) }
        }
        frontChanged(NSWorkspace.shared.frontmostApplication)
        Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.clock = Date() }
        }
    }

    private func frontChanged(_ app: NSRunningApplication?) {
        if app?.bundleIdentifier == Bundle.main.bundleIdentifier { return }
        herdrInFront = app?.bundleIdentifier == Herdr.bundleID
        if herdrInFront, watching != nil { log("live: Herdr came to the front, so the live view closes") }
        if herdrInFront { setMode(.closed) }
    }

    private func take(_ line: String) {
        if fixture != nil, let screen = fixtureScreen(line) {
            prompts[screen.0] = Prompt.parse(screen: screen.1)
            return
        }
        let changed = board.apply(line: line)
        if board.heardAt != nil { feedDown = false }
        if let ms = board.heardAt { heardAt = Date(timeIntervalSince1970: ms / 1000) }
        guard changed else { return }
        let next = board.agents
        let asks = next.filter { $0.lane == .needsYou }
        let keys = Set(asks.map(Self.key))
        let fresh = asks.filter { !seenAsks.contains(Self.key($0)) }
        seenAsks = keys
        agents = next
        fillTimes()
        let was = summary
        let now = Summary(next)
        if Geometry.wing(now) != Geometry.wing(was) {
            withAnimation(Geometry.wing(now) > Geometry.wing(was) ? Motion.grow : Motion.shrink) { summary = now }
        } else {
            summary = now
        }
        if summary != was || !seeded {
            log("agents \(next.count): \(summary.needsYou) need you, \(summary.working) working"
                + (fresh.isEmpty || !seeded ? "" : "; new ask from \(fresh.map(\.address).joined(separator: ", "))"))
        }
        if !seeded {
            seeded = true
            return
        }
        if case .peek(let address) = mode, agent(address)?.lane != .needsYou { setMode(.closed) }
        for a in asks { readPrompt(a) }
        prompts = prompts.filter { k, _ in asks.contains { Self.key($0) == promptFor[k] } }
        if let r = replyingTo, agent(r)?.lane != .yourTurn, progress[r] != .sending {
            replyingTo = nil
            typing = false
        }
        for (address, p) in progress where p != .sending {
            if let a = agent(address), progressFor[address]?.0 == Self.key(a) { continue }
            progress[address] = nil
            progressFor[address] = nil
        }
        // Auto mode shows a permission for under a second while it decides; only peek at one that stays.
        if let first = fresh.first, fixture == nil {
            let key = Self.key(first)
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in
                MainActor.assumeIsolated {
                    guard let self, let now = self.agent(first.address), now.lane == .needsYou,
                          Self.key(now) == key || (first.since == nil && now.message == first.message),
                          self.mode != .open, !self.herdrInFront else { return }
                    self.peek(first.address)
                }
            }
        } else if let first = fresh.first, mode != .open, !herdrInFront {
            peek(first.address)
        }
    }

    static func key(_ a: Agent) -> String { "\(a.address)@\(a.since ?? 0)" }

    func readPrompt(_ a: Agent, force: Bool = false) {
        guard fixture == nil else { return }
        let key = Self.key(a)
        guard force || readAt[a.address] != key, !reading.contains(a.address) else { return }
        reading.insert(a.address)
        readAt[a.address] = key
        Task {
            let p = await Answer.prompt(a.address)
            reading.remove(a.address)
            guard let now = agent(a.address), now.lane == .needsYou else { return }
            guard Self.key(now) == key else {
                readPrompt(now, force: true)
                return
            }
            if p != nil || promptFor[a.address] != key {
                prompts[a.address] = p
                promptFor[a.address] = key
            }
            if progress[a.address] == .sent, p != progressFor[a.address]?.1 {
                progress[a.address] = nil
                progressFor[a.address] = nil
            }
        }
    }

    private func fixtureScreen(_ line: String) -> (String, String)? {
        guard line.contains("\"notch_screen\""),
              let top = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any],
              let s = top["notch_screen"] as? [String: Any],
              let address = s["address"] as? String, let text = s["text"] as? String
        else { return nil }
        return (address, text)
    }

    func show(_ p: Progress, for address: String) { progress[address] = p }

    private func start(_ a: Agent, _ shown: Prompt?) -> Bool {
        guard progress[a.address] != .sending else { return false }
        progress[a.address] = .sending
        progressFor[a.address] = (Self.key(a), shown)
        return true
    }

    /// hc's first snapshot leaves out the status time of another machine's panes: ask hc get once for each.
    private func fillTimes() {
        guard fixture == nil else { return }
        timing = timing.filter { k, _ in agents.contains { $0.address == k } }
        for a in agents where a.since == nil {
            let status = "\(a.state)|\(a.message)"
            var tries = 0
            if let t = timing[a.address], t.status == status {
                if Date().timeIntervalSince(t.at) < 10 || t.tries >= 6 { continue }
                tries = t.tries
            }
            timing[a.address] = (status, Date(), tries + 1)
            let version = board.version(a.address)
            Task {
                guard let s = await Answer.status(a.address), let since = s.since else {
                    await again(a.address, status, "hc get gave none")
                    return
                }
                guard let now = agent(a.address), now.since == nil, s.state == now.state, s.message == now.message,
                      board.fillSince(a.address, since, version: version)
                else {
                    await again(a.address, status, "it moved on while hc answered")
                    return
                }
                seenAsks.remove(Self.key(now))
                agents = board.agents
                if let filled = agent(a.address) { seenAsks.insert(Self.key(filled)) }
                log("status time for \(a.address) from hc get")
                if let filled = agent(a.address), filled.lane == .needsYou { readPrompt(filled) }
            }
        }
    }

    private func again(_ address: String, _ status: String, _ why: String) async {
        log("no status time for \(address): \(why)")
        try? await Task.sleep(for: .seconds(10))
        guard let t = timing[address], t.status == status else { return }
        if t.tries >= 6 {
            log("no status time for \(address) after 6 tries; waiting for its next change")
            return
        }
        fillTimes()
    }

    func choose(_ a: Agent, _ index: Int) {
        guard let shown = prompts[a.address], start(a, shown) else { return }
        Task {
            finish(a, await Answer.choose(a, shown: shown, index: index))
        }
    }

    func reply(_ a: Agent, _ text: String) {
        guard let shown = prompts[a.address], start(a, shown) else { return }
        Task {
            finish(a, await Answer.reply(a, shown: shown, text: text), text: text)
        }
    }

    func message(_ a: Agent, _ text: String) {
        guard start(a, nil) else { return }
        Task {
            finish(a, await Answer.message(a, text: text), text: text)
        }
    }

    private func finish(_ a: Agent, _ outcome: Outcome, text: String? = nil) {
        log("answer \(a.address): \(outcome)")
        guard progressFor[a.address]?.0 == Self.key(a) else { return }
        if agent(a.address).map({ Self.key($0) != Self.key(a) }) ?? true {
            progress[a.address] = nil
            progressFor[a.address] = nil
            let lost: String? = switch outcome {
            case .sent: nil
            case .failed(let why): "\(a.name): \(why)."
            case .changed(let why): text?.isEmpty == false ? "\(a.name): \(why), so nothing was sent." : nil
            }
            if var note = lost {
                if let text, !text.isEmpty {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(text, forType: .string)
                    note += " What you typed is on the clipboard."
                }
                notices = Array((notices + [Notice(at: Date(), text: note)]).suffix(3))
            }
            return
        }
        switch outcome {
        case .sent:
            progress[a.address] = .sent
            if let now = agent(a.address), now.lane == .needsYou { readPrompt(now, force: true) }
        case .changed(let why):
            progress[a.address] = .note("This changed (answered somewhere else?): \(why). Nothing was sent.")
            if let now = agent(a.address), now.lane == .needsYou { readPrompt(now, force: true) }
        case .failed(let why): progress[a.address] = .note("Not sure it went in: \(why).")
        }
    }

    /// While open, re-read every waiting pane now and then: a question can move on without its status changing.
    private func refreshWhileOpen() {
        guard fixture == nil, refresher == nil else { return }
        refresher = Task {
            while !Task.isCancelled && mode == .open {
                for a in agents where a.lane == .needsYou && progress[a.address] != .sending { readPrompt(a, force: true) }
                try? await Task.sleep(for: .seconds(3))
            }
        }
    }

    private func pollMachines() async {
        while true {
            let (code, data) = await Tools.run(Tools.hc, ["machine", "ls", "--json"])
            if code == 0 {
                lostMachines = Machine.list(from: data).filter { !$0.reachable }.map(\.name)
            } else {
                log("hc machine ls failed (exit \(code)); keeping the last machine list")
            }
            try? await Task.sleep(for: .seconds(30))
        }
    }

    func agent(_ address: String) -> Agent? { agents.first { $0.address == address } }

    func peek(_ address: String) {
        setMode(.peek(address))
        peekEnds?.cancel()
        let end = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                if case .peek = self?.mode { self?.setMode(.closed) }
            }
        }
        peekEnds = end
        DispatchQueue.main.asyncAfter(deadline: .now() + 4, execute: end)
    }

    func open() {
        if case .peek(let address) = mode { onTop = address } else { onTop = nil }
        setMode(.open)
        refreshWhileOpen()
    }
    func watch(_ address: String?) {
        guard address != watching else { return }
        withAnimation(Motion.content) { watching = address }
        if address != nil { replyingTo = nil }
    }

    func close() {
        watching = nil
        notices = []
        typing = false
        replyingTo = nil
        setMode(.closed)
    }

    private func setMode(_ m: Mode) {
        guard m != mode else { return }
        if m != .open {
            refresher?.cancel()
            refresher = nil
            watching = nil
        }
        let growing: Bool
        switch (mode, m) {
        case (_, .open): growing = true
        case (.closed, .peek): growing = true
        default: growing = false
        }
        withAnimation(growing ? Motion.grow : Motion.shrink) { mode = m }
    }

    // hc beats every 15 s.
    var feedQuiet: Bool {
        guard fixture == nil else { return false }
        guard let heardAt, !feedDown else { return true }
        return clock.timeIntervalSince(heardAt) > 45 && Date().timeIntervalSince(heardAt) > 45
    }
}

enum Progress: Equatable {
    case sending
    case sent
    case note(String)
}

func log(_ line: String) {
    let stamp = Date().formatted(date: .omitted, time: .standard)
    FileHandle.standardError.write(Data("\(stamp) \(line)\n".utf8))
}
