// SPDX-License-Identifier: GPL-3.0-or-later
// What the island shows, and when (PRD rules 1, 6 to 8, 15).

import AppKit
import NotchCore
import SwiftUI

enum Mode: Equatable {
    case closed
    /// A new ask, shown for a few seconds (rule 7).
    case peek(String)
    case open
}

@MainActor
final class Island: ObservableObject {
    @Published private(set) var agents: [Agent] = []
    @Published private(set) var summary = Summary(needsYou: 0, working: 0)
    @Published private(set) var mode: Mode = .closed
    @Published private(set) var herdrInFront = false
    /// Machines hc has added but cannot reach.
    @Published private(set) var lostMachines: [String] = []
    /// When the feed last said anything; nil before it has.
    @Published private(set) var heardAt: Date?
    @Published private(set) var feedRestarts = 0
    /// Ticks once a minute so ages move.
    @Published private(set) var clock = Date()

    private var board = Board()
    private var feed: Feed?
    /// Each ask seen so far (address and when it began), so only a new one peeks.
    private var seenAsks: Set<String> = []
    private var seeded = false
    private var peekEnds: DispatchWorkItem?
    /// For a test run: a fixed board instead of hc's.
    private let fixture: [String]?

    init(fixture: [String]? = nil) {
        self.fixture = fixture
    }

    func start() {
        if let fixture {
            for line in fixture { take(line) }
        } else {
            feed = Feed(onLine: { [weak self] in self?.take($0) },
                        onRestart: { [weak self] in self?.feedRestarts += 1; log("hc events ended; starting it again") })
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
        // The notch's own window never comes to the front as an app; ignore it.
        if app?.bundleIdentifier == Bundle.main.bundleIdentifier { return }
        herdrInFront = app?.bundleIdentifier == Herdr.bundleID
        if herdrInFront { setMode(.closed) }
    }

    private func take(_ line: String) {
        let changed = board.apply(line: line)
        if let ms = board.heardAt { heardAt = Date(timeIntervalSince1970: ms / 1000) }
        guard changed else { return }
        let next = board.agents
        let asks = next.filter { $0.lane == .needsYou }
        let keys = Set(asks.map { "\($0.address)@\($0.since ?? 0)" })
        let fresh = asks.filter { !seenAsks.contains("\($0.address)@\($0.since ?? 0)") }
        seenAsks = keys
        agents = next
        let was = summary
        summary = Summary(next)
        if summary != was || !seeded {
            log("agents \(next.count): \(summary.needsYou) need you, \(summary.working) working"
                + (fresh.isEmpty || !seeded ? "" : "; new ask from \(fresh.map(\.address).joined(separator: ", "))"))
        }
        if !seeded {
            seeded = true
            return
        }
        if let first = fresh.first, mode != .open, !herdrInFront {
            peek(first.address)
        }
    }

    private func pollMachines() async {
        while true {
            let (code, data) = await Tools.run(Tools.hc, ["machine", "ls", "--json"])
            if code == 0 {
                lostMachines = Machine.list(from: data).filter { !$0.reachable }.map(\.name)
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

    func open() { setMode(.open) }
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

    /// The feed has been quiet past two heartbeats (hc beats every 15 s).
    var feedQuiet: Bool {
        guard fixture == nil else { return false }
        guard let heardAt else { return true }
        return clock.timeIntervalSince(heardAt) > 45 && Date().timeIntervalSince(heardAt) > 45
    }
}

/// One line on stderr (Console.app shows it under the app too).
func log(_ line: String) {
    let stamp = Date().formatted(date: .omitted, time: .standard)
    FileHandle.standardError.write(Data("\(stamp) \(line)\n".utf8))
}
