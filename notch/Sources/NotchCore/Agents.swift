// SPDX-License-Identifier: GPL-3.0-or-later
// What the notch knows about agents: hc's terminals, kept current from `hc events --json`, sorted the way the
// island lists them. Pure: no AppKit, no processes.

import Foundation

/// Whose move it is, in the order the island lists them (PRD rules 3 and 4).
public enum Lane: Int, Comparable, CaseIterable, Sendable {
    /// Blocked: a permission, question or login ask.
    case needsYou = 0
    case working = 1
    /// Done on one of Kevin's own panes: it finished its turn and waits for his next message.
    case yourTurn = 2
    /// Idle, or done on a worker (it reports to its parent, as the status marks treat it).
    case idle = 3

    public static func < (a: Lane, b: Lane) -> Bool { a.rawValue < b.rawValue }

    public var title: String {
        switch self {
        case .needsYou: return "Needs you"
        case .working: return "Working"
        case .yourTurn: return "Your turn"
        case .idle: return "Idle"
        }
    }
}

/// One agent as the island shows it.
public struct Agent: Equatable, Identifiable, Sendable {
    /// hc's address: `t7` here, `mini/t7` on another machine.
    public var address: String
    public var id: String { address }
    /// Pane name label, else the terminal's title, else the address.
    public var name: String
    /// The other machine's name, or nil on this one.
    public var machine: String?
    /// The `where` label ("Knowledge / kb-cleanup-p1").
    public var place: String?
    /// The program's own status words (what it's doing, or what it asks).
    public var message: String
    /// The program's status state: working, blocked, done, idle or error.
    public var state: String
    /// permission, question or auth, when blocked and the program said.
    public var kind: String?
    /// When the status last changed (ms since 1970).
    public var since: Double?
    /// A terminal with no parent: one Kevin types in (coordinator, cosmonaut, workstream tab).
    public var isKevins: Bool
    /// The program hc reports (`claude-code`).
    public var app: String
    public var lane: Lane

    public init(address: String, name: String, machine: String?, place: String?, message: String, state: String,
                kind: String?, since: Double?, isKevins: Bool, app: String) {
        self.address = address
        self.name = name
        self.machine = machine
        self.place = place
        self.message = message
        self.state = state
        self.kind = kind
        self.since = since
        self.isKevins = isKevins
        self.app = app
        self.lane = Agent.lane(state: state, isKevins: isKevins)
    }

    static func lane(state: String, isKevins: Bool) -> Lane {
        switch state {
        case "blocked": return .needsYou
        case "working": return .working
        case "done", "error": return isKevins ? .yourTurn : .idle
        default: return .idle
        }
    }

    /// The island's order: lane, Kevin's own panes before workers, then the longest in that state first.
    public static func ordered(_ agents: [Agent]) -> [Agent] {
        agents.sorted { a, b in
            if a.lane != b.lane { return a.lane < b.lane }
            if a.isKevins != b.isKevins { return a.isKevins }
            let sa = a.since ?? .greatestFiniteMagnitude, sb = b.since ?? .greatestFiniteMagnitude
            if sa != sb { return sa < sb }
            return a.address < b.address
        }
    }
}

/// hc's terminals, kept from the feed's snapshot and the events after it.
public struct Board: Sendable {
    /// Each terminal's facts as hc last gave them (JSON objects), by address.
    private var terminals: [String: [String: JSONValue]] = [:]
    /// The last event applied; events at or below it are old news after a fresh snapshot.
    public private(set) var seq: UInt64 = 0
    /// When the feed last said anything, a heartbeat included (ms since 1970).
    public private(set) var heardAt: Double?

    public init() {}

    /// Feeds one line of `hc events --json`. Returns true when the agents may have changed.
    @discardableResult
    public mutating func apply(line: String, now: Double = Date().timeIntervalSince1970 * 1000) -> Bool {
        guard let data = line.data(using: .utf8),
              let value = try? JSONDecoder().decode(JSONValue.self, from: data),
              case .object(let top) = value else { return false }
        heardAt = now
        // The first line, and the fresh one after `missed`: { seq, terminals }.
        if case .array(let list)? = top["terminals"] {
            terminals = [:]
            for case .object(let t) in list {
                if case .string(let address)? = t["address"] { terminals[address] = t }
            }
            seq = top["seq"]?.uint ?? 0
            return true
        }
        guard case .string(let method)? = top["method"], case .object(let params)? = top["params"] else { return false }
        if method == "missed" {
            // A fresh snapshot follows on its own line; nothing to do until then.
            return false
        }
        guard method == "event" else { return false }
        if let s = params["seq"]?.uint {
            if s <= seq { return false }
            seq = s
        }
        guard case .string(let address)? = params["terminal"], case .string(let type)? = params["type"] else { return false }
        let fields: [String: JSONValue]
        if case .object(let d)? = params["data"] { fields = d } else { fields = [:] }
        switch type {
        case "created":
            terminals[address] = fields
        case "removed":
            terminals[address] = nil
        case "finished":
            var t = terminals[address] ?? ["address": .string(address)]
            for (k, v) in fields { t[k] = v }
            t["state"] = .string("finished")
            terminals[address] = t
        case "lost":
            var t = terminals[address] ?? ["address": .string(address)]
            for (k, v) in fields { t[k] = v }
            t["state"] = .string("lost")
            terminals[address] = t
        case "status":
            var t = terminals[address] ?? ["address": .string(address)]
            if fields["status"] != nil || fields["status_ms"] != nil {
                for (k, v) in fields { t[k] = v }
            } else {
                // The Status record itself.
                t["status"] = .object(fields)
            }
            terminals[address] = t
        default:
            // labels, title, turn, foreground, keep, restarted, size: the changed facts by name.
            var t = terminals[address] ?? ["address": .string(address)]
            for (k, v) in fields { t[k] = v }
            terminals[address] = t
        }
        return true
    }

    /// Live terminals whose program reports an agent status, in the island's order.
    public var agents: [Agent] {
        Agent.ordered(terminals.values.compactMap(Board.agent))
    }

    static func agent(_ t: [String: JSONValue]) -> Agent? {
        guard case .string(let address)? = t["address"] else { return nil }
        if case .string(let s)? = t["state"], s != "live" { return nil }
        guard case .object(let status)? = t["status"],
              case .string(let app)? = status["app"], !app.isEmpty,
              case .string(let state)? = status["state"] else { return nil }
        var labels: [String: String] = [:]
        if case .object(let l)? = t["labels"] {
            for (k, v) in l { if case .string(let s) = v { labels[k] = s } }
        }
        var name = labels["pane.name"] ?? ""
        if name.isEmpty, case .string(let title)? = t["title"] { name = title }
        if name.isEmpty, case .string(let n)? = t["name"] { name = n }
        if name.isEmpty { name = address }
        let slash = address.lastIndex(of: "/")
        let machine = slash.map { String(address[..<$0]) }
        var parent: String?
        if case .string(let p)? = t["parent"], !p.isEmpty { parent = p }
        var message = ""
        if case .string(let m)? = status["msg"] { message = m }
        var kind: String?
        if case .string(let k)? = status["kind"] { kind = k }
        return Agent(address: address, name: name, machine: machine, place: labels["where"], message: message,
                     state: state, kind: kind, since: t["status_ms"]?.double, isKevins: parent == nil, app: app)
    }
}

/// What a blocked agent asks, from hc's status words: Claude Code says "approve Bash: <command>" for a permission.
public struct Ask: Equatable, Sendable {
    /// "Needs permission", "Asks a question", "Needs a login", "Needs you".
    public var label: String
    /// The tool a permission is for ("Bash"), when it said.
    public var tool: String?
    /// The command, or the question, without the "approve Tool:" prefix.
    public var body: String

    public init(kind: String?, message: String) {
        switch kind {
        case "permission": label = "Needs permission"
        case "question": label = "Asks a question"
        case "auth": label = "Needs a login"
        default: label = "Needs you"
        }
        tool = nil
        body = message
        if message.hasPrefix("approve "), let colon = message.range(of: ": ") {
            let name = message[message.index(message.startIndex, offsetBy: 8)..<colon.lowerBound]
            if !name.isEmpty, !name.contains(" ") {
                tool = String(name)
                body = String(message[colon.upperBound...])
            }
        }
    }

    /// One line: "Needs permission · Bash".
    public var short: String { tool.map { "\(label) · \($0)" } ?? label }
}

/// What the closed island says (PRD rule 6).
public struct Summary: Equatable, Sendable {
    public var needsYou: Int
    public var working: Int

    public init(needsYou: Int, working: Int) {
        self.needsYou = needsYou
        self.working = working
    }

    public init(_ agents: [Agent]) {
        needsYou = agents.filter { $0.lane == .needsYou }.count
        working = agents.filter { $0.lane == .working }.count
    }
}

/// "4m", "2h", "3d": how long an agent has been in its state.
public func age(since ms: Double?, now: Double = Date().timeIntervalSince1970 * 1000) -> String {
    guard let ms else { return "" }
    let s = max(0, (now - ms) / 1000)
    if s < 60 { return "now" }
    if s < 3600 { return "\(Int(s / 60))m" }
    if s < 86400 { return "\(Int(s / 3600))h" }
    return "\(Int(s / 86400))d"
}

/// A machine hc has added, from `hc machine ls --json` (PRD rule 1: an unreachable one gets a quiet line).
public struct Machine: Equatable, Sendable {
    public var name: String
    public var reachable: Bool

    public init(name: String, reachable: Bool) {
        self.name = name
        self.reachable = reachable
    }

    public static func list(from data: Data) -> [Machine] {
        guard case .object(let top)? = try? JSONDecoder().decode(JSONValue.self, from: data),
              case .array(let list)? = top["machines"] else { return [] }
        return list.compactMap { v in
            guard case .object(let m) = v, case .string(let name)? = m["name"] else { return nil }
            var state = ""
            if case .string(let s)? = m["state"] { state = s }
            return Machine(name: name, reachable: state == "connected")
        }
    }
}

/// Any JSON value, so the board keeps facts it does not name.
public enum JSONValue: Codable, Equatable, Sendable {
    case null
    case bool(Bool)
    case number(Double)
    case string(String)
    case array([JSONValue])
    case object([String: JSONValue])

    public init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .null }
        else if let b = try? c.decode(Bool.self) { self = .bool(b) }
        else if let n = try? c.decode(Double.self) { self = .number(n) }
        else if let s = try? c.decode(String.self) { self = .string(s) }
        else if let a = try? c.decode([JSONValue].self) { self = .array(a) }
        else { self = .object(try c.decode([String: JSONValue].self)) }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .null: try c.encodeNil()
        case .bool(let b): try c.encode(b)
        case .number(let n): try c.encode(n)
        case .string(let s): try c.encode(s)
        case .array(let a): try c.encode(a)
        case .object(let o): try c.encode(o)
        }
    }

    var double: Double? { if case .number(let n) = self { return n }; return nil }
    var uint: UInt64? { if case .number(let n) = self, n >= 0 { return UInt64(n) }; return nil }
}
