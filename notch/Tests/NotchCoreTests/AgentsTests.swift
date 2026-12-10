// SPDX-License-Identifier: GPL-3.0-or-later

import XCTest
@testable import NotchCore

final class AgentsTests: XCTestCase {
    func terminal(_ address: String, state: String?, parent: String? = nil, kind: String? = nil, msg: String = "",
                  ms: Double = 1000, name: String? = nil, title: String = "a title", where place: String? = nil,
                  live: String = "live", app: String = "claude-code") -> String {
        var t: [String: Any] = ["address": address, "state": live, "title": title, "status_ms": ms]
        if let parent { t["parent"] = parent } else { t["parent"] = NSNull() }
        var labels: [String: String] = [:]
        if let name { labels["pane.name"] = name }
        if let place { labels["where"] = place }
        t["labels"] = labels
        if let state {
            var s: [String: Any] = ["app": app, "state": state, "msg": msg]
            if let kind { s["kind"] = kind }
            t["status"] = s
        } else {
            t["status"] = NSNull()
        }
        let data = try! JSONSerialization.data(withJSONObject: t)
        return String(data: data, encoding: .utf8)!
    }

    func snapshot(_ terminals: [String], seq: Int = 10) -> String {
        "{\"channel\":null,\"seq\":\(seq),\"terminals\":[\(terminals.joined(separator: ","))]}"
    }

    func event(_ type: String, _ address: String, seq: Int, data: String) -> String {
        "{\"jsonrpc\":\"2.0\",\"method\":\"event\",\"params\":{\"data\":\(data),\"seq\":\(seq),\"terminal\":\"\(address)\",\"type\":\"\(type)\"}}"
    }

    func testMissingStatusTimeIsFilledOnce() {
        var board = Board()
        let mini = terminal("mini/t1", state: "blocked", kind: "permission", msg: "approve Bash: ls")
            .replacingOccurrences(of: "\"status_ms\":1000", with: "\"status_ms\":null")
        XCTAssertTrue(mini.contains("null"))
        board.apply(line: snapshot([mini]))
        XCTAssertNil(board.agents.first?.since)
        let first = board.version("mini/t1")
        XCTAssertTrue(board.fillSince("mini/t1", 5000, version: first))
        XCTAssertEqual(board.agents.first?.since, 5000)
        XCTAssertFalse(board.fillSince("mini/t1", 6000, version: first))
        XCTAssertFalse(board.fillSince("mini/gone", 6000, version: board.version("mini/gone")))
        // The same status again keeps its time.
        let same = "{\"status\":{\"app\":\"claude-code\",\"kind\":\"permission\",\"msg\":\"approve Bash: ls\",\"state\":\"blocked\"}}"
        board.apply(line: event("status", "mini/t1", seq: 11, data: same))
        XCTAssertEqual(board.agents.first?.since, 5000)
        // A change clears it; a time fetched before the change is not stored.
        board.apply(line: event("status", "mini/t1", seq: 12,
                                data: "{\"status\":{\"app\":\"claude-code\",\"state\":\"working\",\"msg\":\"x\"}}"))
        XCTAssertNil(board.agents.first?.since)
        XCTAssertFalse(board.fillSince("mini/t1", 7000, version: first))
        let second = board.version("mini/t1")
        // A fresh snapshot after the fetch began also drops its time.
        board.apply(line: snapshot([terminal("mini/t1", state: "working", msg: "x")
            .replacingOccurrences(of: "\"status_ms\":1000", with: "\"status_ms\":null")], seq: 20))
        XCTAssertFalse(board.fillSince("mini/t1", 7000, version: second))
        XCTAssertTrue(board.fillSince("mini/t1", 7000, version: board.version("mini/t1")))
        // A pane only ever seen in snapshots: a fetch begun before the next one is dropped too.
        let quiet = terminal("mini/t2", state: "blocked", kind: "permission", msg: "approve Bash: ls")
            .replacingOccurrences(of: "\"status_ms\":1000", with: "\"status_ms\":null")
        board.apply(line: snapshot([quiet], seq: 30))
        let before = board.version("mini/t2")
        board.apply(line: snapshot([quiet], seq: 31))
        XCTAssertFalse(board.fillSince("mini/t2", 8000, version: before))
        XCTAssertTrue(board.fillSince("mini/t2", 8000, version: board.version("mini/t2")))
        // Removed and made again at the same address between two snapshots: the old fetch is dropped.
        board.apply(line: snapshot([quiet], seq: 40))
        let old = board.version("mini/t2")
        board.apply(line: event("removed", "mini/t2", seq: 41, data: "{}"))
        board.apply(line: event("created", "mini/t2", seq: 42, data: quiet))
        XCTAssertFalse(board.fillSince("mini/t2", 9000, version: old))
        XCTAssertTrue(board.fillSince("mini/t2", 9000, version: board.version("mini/t2")))
    }

    func testSnapshotKeepsOnlyLiveAgentsInIslandOrder() {
        var board = Board()
        board.apply(line: snapshot([
            terminal("t1", state: "done", ms: 100),
            terminal("t2", state: "done", parent: "t1", ms: 50),
            terminal("t3", state: "working", ms: 300),
            terminal("t4", state: "blocked", parent: "t1", kind: "permission", msg: "approve Bash: ls", ms: 200),
            terminal("t5", state: "blocked", kind: "question", msg: "Which one?", ms: 400),
            terminal("t6", state: nil),
            terminal("t7", state: "working", live: "finished"),
            terminal("mini/t8", state: "idle", ms: 10),
        ]))
        let agents = board.agents
        XCTAssertEqual(agents.map(\.address), ["t5", "t4", "t3", "t1", "mini/t8", "t2"])
        XCTAssertEqual(agents.map(\.lane), [.needsYou, .needsYou, .working, .yourTurn, .idle, .idle])
        XCTAssertEqual(agents[1].kind, "permission")
        XCTAssertEqual(agents[1].message, "approve Bash: ls")
        XCTAssertEqual(agents[4].machine, "mini")
        XCTAssertNil(agents[0].machine)
        XCTAssertEqual(Summary(agents), Summary(needsYou: 2, working: 1))
    }

    func testKevinsPanesComeFirstThenLongestWaiting() {
        var board = Board()
        board.apply(line: snapshot([
            terminal("t1", state: "blocked", parent: "t9", ms: 10),
            terminal("t2", state: "blocked", ms: 300),
            terminal("t3", state: "blocked", ms: 200),
        ]))
        XCTAssertEqual(board.agents.map(\.address), ["t3", "t2", "t1"])
    }

    func testNameIsPaneLabelThenTitle() {
        var board = Board()
        board.apply(line: snapshot([
            terminal("t1", state: "idle", name: "Reviewing", title: "x", where: "Knowledge / kb"),
            terminal("t2", state: "idle", title: "Only a title"),
        ]))
        let byAddress = Dictionary(uniqueKeysWithValues: board.agents.map { ($0.address, $0) })
        XCTAssertEqual(byAddress["t1"]?.name, "Reviewing")
        XCTAssertEqual(byAddress["t1"]?.place, "Knowledge / kb")
        XCTAssertEqual(byAddress["t2"]?.name, "Only a title")
    }

    func testEventsUpdateTheBoard() {
        var board = Board()
        board.apply(line: snapshot([terminal("t1", state: "working", ms: 100)], seq: 10))
        board.apply(line: event("status", "t1", seq: 11,
                                data: "{\"status\":{\"app\":\"claude-code\",\"state\":\"blocked\",\"kind\":\"permission\",\"msg\":\"approve Bash: rm x\"},\"status_ms\":500}"))
        XCTAssertEqual(board.agents.first?.lane, .needsYou)
        XCTAssertEqual(board.agents.first?.since, 500)
        board.apply(line: event("status", "t1", seq: 12, data: "{\"app\":\"claude-code\",\"state\":\"working\",\"msg\":\"Reading\"}"))
        XCTAssertEqual(board.agents.first?.lane, .working)
        XCTAssertEqual(board.agents.first?.message, "Reading")
        board.apply(line: event("labels", "t1", seq: 13, data: "{\"labels\":{\"pane.name\":\"Renamed\"}}"))
        XCTAssertEqual(board.agents.first?.name, "Renamed")
        board.apply(line: event("labels", "t1", seq: 12, data: "{\"labels\":{\"pane.name\":\"Stale\"}}"))
        XCTAssertEqual(board.agents.first?.name, "Renamed")
        board.apply(line: event("finished", "t1", seq: 14, data: "{\"exit_code\":0,\"finished_ms\":900,\"reason\":\"exited\"}"))
        XCTAssertTrue(board.agents.isEmpty)
        board.apply(line: event("created", "t2", seq: 15, data: terminal("t2", state: "idle")))
        XCTAssertEqual(board.agents.map(\.address), ["t2"])
        board.apply(line: event("removed", "t2", seq: 16, data: "{}"))
        XCTAssertTrue(board.agents.isEmpty)
    }

    func testCreatedWithoutAddressAndLost() {
        var board = Board()
        board.apply(line: snapshot([], seq: 1))
        board.apply(line: event("created", "mini/t9", seq: 2,
                                data: "{\"state\":\"live\",\"status\":{\"app\":\"claude-code\",\"state\":\"working\"}}"))
        XCTAssertEqual(board.agents.map(\.address), ["mini/t9"])
        board.apply(line: event("lost", "mini/t9", seq: 3, data: "{}"))
        XCTAssertTrue(board.agents.isEmpty)
    }

    func testFreshSnapshotReplacesEverything() {
        var board = Board()
        board.apply(line: snapshot([terminal("t1", state: "idle")], seq: 10))
        board.apply(line: "{\"jsonrpc\":\"2.0\",\"method\":\"missed\",\"params\":{}}")
        board.apply(line: snapshot([terminal("t2", state: "idle")], seq: 40))
        XCTAssertEqual(board.agents.map(\.address), ["t2"])
        XCTAssertEqual(board.seq, 40)
    }

    func testHeartbeatCountsAsHeard() {
        var board = Board()
        XCTAssertFalse(board.apply(line: "{\"jsonrpc\":\"2.0\",\"method\":\"heartbeat\",\"params\":{\"seq\":3}}", now: 42))
        XCTAssertEqual(board.heardAt, 42)
        XCTAssertFalse(board.apply(line: "not json", now: 50))
        XCTAssertEqual(board.heardAt, 42)
    }

    func testMachines() {
        let json = "{\"machines\":[{\"name\":\"mini\",\"state\":\"connected\"},{\"name\":\"thinkpad\",\"state\":\"unreachable\",\"why\":\"x\"},{\"name\":\"box\",\"state\":\"connecting\"}]}"
        XCTAssertEqual(Machine.list(from: Data(json.utf8)),
                       [Machine(name: "mini", reachable: true), Machine(name: "thinkpad", reachable: false),
                        Machine(name: "box", reachable: true)])
    }

    func testAsk() {
        let p = Ask(kind: "permission", message: "approve Bash: cd x && npm test")
        XCTAssertEqual(p.tool, "Bash")
        XCTAssertEqual(p.body, "cd x && npm test")
        XCTAssertEqual(p.short, "Needs permission · Bash")
        let q = Ask(kind: "question", message: "Which week: this one or last?")
        XCTAssertNil(q.tool)
        XCTAssertEqual(q.body, "Which week: this one or last?")
        XCTAssertEqual(q.short, "Asks a question")
        XCTAssertEqual(Ask(kind: nil, message: "approve the plan: yes").tool, nil)
    }

    func testAge() {
        XCTAssertEqual(age(since: 0, now: 30_000), "now")
        XCTAssertEqual(age(since: 0, now: 4 * 60_000), "4m")
        XCTAssertEqual(age(since: 0, now: 2 * 3_600_000), "2h")
        XCTAssertEqual(age(since: nil), "")
    }
}
