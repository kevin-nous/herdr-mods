// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import NotchCore

enum Outcome: Equatable {
    case sent
    case changed(String)
    case failed(String)
}

enum Answer {
    static func prompt(_ address: String) async -> Prompt? {
        let (code, data) = await Tools.run(Tools.hc, ["read", address, "--json"])
        guard code == 0, let text = PaneStatus.screen(data) else { return nil }
        return Prompt.parse(screen: text)
    }

    static func status(_ address: String) async -> PaneStatus? {
        let (code, data) = await Tools.run(Tools.hc, ["get", address, "--json"])
        return code == 0 ? PaneStatus.from(data) : nil
    }

    private static func check(_ agent: Agent, _ shown: Prompt) async -> Guard.Verdict {
        let now = await status(agent.address)
        let (code, data) = await Tools.run(Tools.hc, ["read", agent.address, "--json"])
        let screen = code == 0 ? PaneStatus.screen(data) : nil
        return Guard.check(shown: shown, since: agent.since, message: agent.message, now: now, screen: screen)
    }

    private static func press(_ address: String, _ keys: [String]) async -> Bool {
        let (code, _) = await Tools.run(Tools.hc, ["keys", address] + keys)
        return code == 0
    }

    private static func screen(_ address: String) async -> String? {
        let (code, data) = await Tools.run(Tools.hc, ["read", address, "--json"])
        return code == 0 ? PaneStatus.screen(data) : nil
    }

    /// Claude Code's line after an Esc: how many the screen holds, and whether the newest sits at the bottom.
    private static func refusals(_ screen: String) -> (count: Int, atBottom: Bool) {
        let lines = screen.components(separatedBy: "\n").filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        let isRefusal = { (l: String) in l.contains("What should Claude do instead?") }
        return (lines.filter(isRefusal).count, lines.suffix(10).contains(where: isRefusal))
    }

    private static func tookIt(_ agent: Agent, _ shown: Prompt) async -> Bool {
        for _ in 0..<12 {
            try? await Task.sleep(for: .milliseconds(500))
            if let s = await status(agent.address), s.state != "blocked" || s.since != agent.since { return true }
            if let p = await prompt(agent.address), p != shown { return true }
        }
        return false
    }

    /// `hc send`, gated by hc itself when the pane is idle; hc refuses a blocked pane without --force.
    private static func send(_ address: String, _ text: String, idle: Bool) async -> Bool {
        let (code, _) = await Tools.run(Tools.hc, ["send"] + (idle ? ["--if", "idle"] : []) + [address, text], timeout: 75)
        return code == 0
    }

    private static func refusal(_ agent: Agent, _ shown: Prompt) -> Outcome? {
        if agent.kind == "auth" || shown.isPlan { return .failed("this one is answered in Herdr") }
        if shown.typing { return .changed("someone is typing an answer in it") }
        return nil
    }

    static func choose(_ agent: Agent, shown: Prompt, index: Int) async -> Outcome {
        if let no = refusal(agent, shown) { return no }
        guard let keys = shown.keys(for: index) else { return .failed("that choice can't be pressed from here") }
        if case .changed(let why) = await check(agent, shown) { return .changed(why) }
        log("answer \(agent.address): \(shown.choices[index].label) (\(keys.joined(separator: " ")))")
        guard await press(agent.address, keys) else { return .failed("hc couldn't press the key") }
        return await tookIt(agent, shown) ? .sent : .failed("it didn't take the answer: open it to see")
    }

    static func reply(_ agent: Agent, shown: Prompt, text: String) async -> Outcome {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return .failed("nothing to send") }
        if let no = refusal(agent, shown) { return no }
        if case .changed(let why) = await check(agent, shown) { return .changed(why) }
        if let own = shown.typeOwn, let keys = shown.keys(for: own) {
            log("answer \(agent.address): typed reply")
            guard await press(agent.address, keys) else { return .failed("hc couldn't press the key") }
            var box: Prompt?
            for _ in 0..<8 {
                try? await Task.sleep(for: .milliseconds(250))
                if let p = await prompt(agent.address), p.typing, p.cursor == own, p.header == shown.header,
                   p.title == shown.title, p.choices == shown.choices {
                    box = p
                    break
                }
            }
            guard let box else { return .failed("its reply box didn't open: open it to see") }
            if case .changed(let why) = await check(agent, box) { return .changed(why) }
            let (code, _) = await Tools.run(Tools.hc, ["send", "--force", agent.address, text])
            guard code == 0 else { return .failed("hc couldn't type the reply") }
            return await tookIt(agent, box) ? .sent : .failed("it didn't take the reply: open it to see")
        }
        guard agent.kind == "permission", shown.numbered else { return .failed("this one can't take a typed reply") }
        log("answer \(agent.address): refused with a typed reply")
        guard let now = await screen(agent.address), Prompt.parse(screen: now) == shown else {
            return .changed("its question has moved on")
        }
        let before = refusals(now).count
        guard await press(agent.address, ["esc"]) else { return .failed("hc couldn't press the key") }
        var after: PaneStatus?
        for _ in 0..<12 {
            try? await Task.sleep(for: .milliseconds(250))
            if let s = await status(agent.address), s.state == "idle" || s.state == "done" { after = s; break }
        }
        guard let after else { return .failed("it's still asking: open it to see") }
        var refused = false
        for _ in 0..<8 {
            if let s = await screen(agent.address) {
                let r = refusals(s)
                if r.count > before, r.atBottom { refused = true; break }
            }
            try? await Task.sleep(for: .milliseconds(250))
        }
        guard refused else { return .failed("Esc went in, but it didn't show the no, so the reply wasn't sent: open it to see") }
        return await send(agent.address, text, idle: after.state == "idle")
            ? .sent : .failed("it said no, but the reply didn't go in: open it to see")
    }

    /// A message to one of Kevin's own panes that has finished its turn.
    static func message(_ agent: Agent, text: String) async -> Outcome {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return .failed("nothing to send") }
        guard let now = await status(agent.address) else { return .changed("hc didn't answer") }
        guard now.state == "idle" || now.state == "done", now.since == agent.since, agent.since != nil else {
            return .changed("it has moved on")
        }
        log("message \(agent.address)")
        return await send(agent.address, text, idle: now.state == "idle") ? .sent : .failed("hc couldn't send it")
    }
}
