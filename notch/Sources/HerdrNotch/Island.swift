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

    private var board = Board()
    private var feed: Feed?
    private var seenAsks: Set<String> = []
    private var seeded = false
    private var peekEnds: DispatchWorkItem?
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
        if herdrInFront { setMode(.closed) }
    }

    private func take(_ line: String) {
        let changed = board.apply(line: line)
        if board.heardAt != nil { feedDown = false }
        if let ms = board.heardAt { heardAt = Date(timeIntervalSince1970: ms / 1000) }
        guard changed else { return }
        let next = board.agents
        let asks = next.filter { $0.lane == .needsYou }
        let keys = Set(asks.map { "\($0.address)@\($0.since ?? 0)" })
        let fresh = asks.filter { !seenAsks.contains("\($0.address)@\($0.since ?? 0)") }
        seenAsks = keys
        agents = next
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
        if case .peek(let address) = mode, agent(address) == nil { setMode(.closed) }
        if let first = fresh.first, mode != .open, !herdrInFront {
            peek(first.address)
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
    }
    func close() { setMode(.closed) }

    private func setMode(_ m: Mode) {
        guard m != mode else { return }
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

func log(_ line: String) {
    let stamp = Date().formatted(date: .omitted, time: .standard)
    FileHandle.standardError.write(Data("\(stamp) \(line)\n".utf8))
}
