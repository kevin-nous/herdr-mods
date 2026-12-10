// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

public struct Choice: Equatable, Sendable {
    public init(number: Int?, label: String, detail: String?) {
        self.number = number
        self.label = label
        self.detail = detail
    }

    /// The digit Claude Code takes for it; nil when its list isn't numbered.
    public let number: Int?
    public let label: String
    public let detail: String?
}

public struct Prompt: Equatable, Sendable {
    /// The tab line of a question ("Ask · Fruit", "Ask  Colour ✔   Size   Submit"); nil for a permission.
    public let header: String?
    public let title: String
    public let choices: [Choice]
    public let cursor: Int
    /// A permission's command or file, as boxed between dashed rules above "Do you want to proceed?".
    public var body: String? = nil
    /// The "Type something else" box is open for typing (its footer offers "ctrl+g to edit in Vim").
    public var typing = false

    public var numbered: Bool { choices.first?.number != nil }

    /// Claude Code's plan approval ends with "No, keep planning".
    public var isPlan: Bool { choices.contains { $0.label.lowercased().contains("keep planning") } }

    /// The choice that opens a box to type into ("Type something else").
    public var typeOwn: Int? {
        choices.firstIndex { $0.label.lowercased().hasPrefix("type something") }
    }

    public func keys(for index: Int) -> [String]? {
        guard choices.indices.contains(index) else { return nil }
        if let n = choices[index].number { return n < 10 ? [String(n)] : nil }
        let step = index - cursor
        return Array(repeating: step > 0 ? "down" : "up", count: abs(step)) + ["enter"]
    }

    public static func parse(screen: String) -> Prompt? {
        let lines = screen.components(separatedBy: "\n").map { $0.replacingOccurrences(of: "\u{00A0}", with: " ") }
        guard let footer = lines.lastIndex(where: { $0.lowercased().contains("esc to cancel") }),
              lines[(footer + 1)...].allSatisfy({ $0.trimmingCharacters(in: .whitespaces).isEmpty })
        else { return nil }
        let start = (lines[..<footer].lastIndex(where: isRule) ?? -1) + 1
        let region = Array(lines[start..<footer])
        guard var prompt = numberedPrompt(region) ?? plainPrompt(region) else { return nil }
        prompt.typing = lines[footer].lowercased().contains("edit in vim")
        if start >= 2, isDashed(lines[start - 1]) {
            // A box whose top isn't in reach can't be shown, so the dialog isn't offered as answerable.
            guard let open = lines[..<(start - 1)].lastIndex(where: isDashed), start - 1 - open <= 40,
                  !lines[(open + 1)..<(start - 1)].contains(where: isRule)
            else { return nil }
            let boxed = lines[(open + 1)..<(start - 1)].map { line in
                let t = line.trimmingCharacters(in: .whitespaces)
                return t.hasPrefix("│") ? String(t.dropFirst()).trimmingCharacters(in: .whitespaces) : t
            }
            let text = boxed.drop { $0.isEmpty }.reversed().drop { $0.isEmpty }.reversed().joined(separator: "\n")
            if !text.isEmpty { prompt.body = text }
        }
        return prompt
    }

    private static func isDashed(_ line: String) -> Bool {
        let t = line.trimmingCharacters(in: .whitespaces)
        return t.count > 8 && t.allSatisfy { $0 == "╌" }
    }

    private static func isRule(_ line: String) -> Bool {
        let t = line.trimmingCharacters(in: .whitespaces)
        return t.count > 8 && t.allSatisfy { $0 == "─" || $0 == "╌" || $0 == "━" }
    }

    private static func indent(_ line: String) -> Int { line.prefix { $0 == " " }.count }

    private static func trimmed(_ s: Substring) -> String { s.trimmingCharacters(in: .whitespaces) }

    /// "  ❯ 1. Red" or "    2. Green": (selected, number, label, column the number starts at).
    private static func option(_ line: String) -> (Bool, Int, String, Int)? {
        var rest = Substring(line)
        let lead = indent(line)
        rest = rest.dropFirst(lead)
        var selected = false
        if rest.hasPrefix("❯") {
            selected = true
            rest = rest.dropFirst().drop { $0 == " " }
        }
        let col = line.count - rest.count
        let digits = rest.prefix { $0.isNumber }
        guard !digits.isEmpty, digits.count <= 2, let n = Int(digits) else { return nil }
        rest = rest.dropFirst(digits.count)
        guard rest.hasPrefix(". ") else { return nil }
        let label = trimmed(rest.dropFirst(2))
        guard !label.isEmpty else { return nil }
        return (selected, n, label, col)
    }

    private static func numberedPrompt(_ region: [String]) -> Prompt? {
        var choices: [Choice] = []
        var cursor: Int?
        var firstRow: Int?
        var col = 0
        var detail: [String] = []

        func close() {
            guard let last = choices.last else { return }
            choices[choices.count - 1] = Choice(number: last.number, label: last.label,
                                                detail: detail.isEmpty ? nil : detail.joined(separator: " "))
            detail = []
        }

        for (i, line) in region.enumerated() {
            if let (selected, n, label, c) = option(line), n == choices.count + 1, choices.isEmpty || c == col {
                close()
                if choices.isEmpty { firstRow = i; col = c }
                if selected {
                    if cursor != nil { return nil }
                    cursor = choices.count
                }
                choices.append(Choice(number: n, label: label, detail: nil))
            } else if !choices.isEmpty {
                let t = line.trimmingCharacters(in: .whitespaces)
                if t.isEmpty { continue }
                guard indent(line) > col else { return nil }
                detail.append(t)
            }
        }
        close()
        guard choices.count >= 2, let cursor, let firstRow else { return nil }
        if choices.contains(where: { isCheckbox($0.label) }) { return nil }
        var above = region[..<firstRow].map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        var header: String?
        if let h = above.first, h.hasPrefix("Ask") || h.hasPrefix("←") {
            header = h
            above.removeFirst()
        }
        if header == nil, above.count > 1 { above = [above.last!] }
        guard !above.isEmpty else { return nil }
        return Prompt(header: header, title: above.joined(separator: "\n"), choices: choices, cursor: cursor)
    }

    private static func isCheckbox(_ label: String) -> Bool {
        ["[ ]", "[✔]", "[x]", "[X]", "☐", "☑", "☒", "◯", "◉"].contains { label.hasPrefix($0) }
    }

    /// The folder-trust kind: "❯ No, exit" over "  Yes, I trust…", no numbers.
    private static func plainPrompt(_ region: [String]) -> Prompt? {
        var rows = region
        while let last = rows.last, last.trimmingCharacters(in: .whitespaces).isEmpty { rows.removeLast() }
        var block: [String] = []
        while let last = rows.last, !last.trimmingCharacters(in: .whitespaces).isEmpty {
            block.insert(last, at: 0)
            rows.removeLast()
        }
        guard block.count >= 2 else { return nil }
        var choices: [Choice] = []
        var cursor: Int?
        var col: Int?
        for line in block {
            var rest = Substring(line).drop { $0 == " " }
            if rest.hasPrefix("❯") {
                if cursor != nil { return nil }
                cursor = choices.count
                rest = rest.dropFirst().drop { $0 == " " }
            }
            let c = line.count - rest.count
            if col == nil { col = c }
            guard c == col, !rest.isEmpty else { return nil }
            choices.append(Choice(number: nil, label: trimmed(rest), detail: nil))
        }
        guard let cursor else { return nil }
        let title = rows.map { $0.trimmingCharacters(in: .whitespaces) }.last { !$0.isEmpty } ?? ""
        return Prompt(header: nil, title: title, choices: choices, cursor: cursor)
    }
}

public struct PaneStatus: Equatable, Sendable {
    public let state: String
    public let message: String
    public let since: Double?

    public init(state: String, message: String, since: Double?) {
        self.state = state
        self.message = message
        self.since = since
    }

    public static func from(_ data: Data) -> PaneStatus? {
        guard let top = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let status = top["status"] as? [String: Any], let state = status["state"] as? String
        else { return nil }
        return PaneStatus(state: state, message: status["msg"] as? String ?? "",
                          since: (top["status_ms"] as? NSNumber)?.doubleValue)
    }

    public static func screen(_ data: Data) -> String? {
        (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["text"] as? String
    }
}

/// Claude Code writes "What should Claude do instead?" under a tool call that Esc refused.
public enum Refusal {
    private static func lines(_ screen: String) -> [String] {
        screen.components(separatedBy: "\n").filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
    }

    private static func isRefusal(_ line: String) -> Bool { line.contains("What should Claude do instead?") }

    /// The dialog has gone, and a refusal line that wasn't on screen before sits just above the input box.
    public static func took(before: String, after: String) -> Bool {
        let now = lines(after)
        return Prompt.parse(screen: after) == nil
            && now.filter(isRefusal).count > lines(before).filter(isRefusal).count
            && now.suffix(10).contains(where: isRefusal)
    }
}

public enum Guard {
    public enum Verdict: Equatable { case go, changed(String) }

    public static func check(shown: Prompt, since: Double?, message: String,
                             now: PaneStatus?, screen: String?) -> Verdict {
        guard let now else { return .changed("hc didn't answer") }
        guard now.state == "blocked" else { return .changed("it isn't waiting any more") }
        guard let since, now.since == since, now.message == message else { return .changed("it's asking something new") }
        guard let screen, let fresh = Prompt.parse(screen: screen) else { return .changed("its question isn't on screen") }
        guard fresh == shown else { return .changed("its question has moved on") }
        return .go
    }
}
