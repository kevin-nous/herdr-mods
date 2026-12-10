// SPDX-License-Identifier: GPL-3.0-or-later
// Answering a waiting pane through hc. Every press is checked against a fresh read of the pane first
// (PRD rules 10 to 14): if it no longer shows what was answered, nothing is pressed.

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

    /// Waits for the pane to leave the prompt it showed: a new status, or a different dialog on screen.
    private static func tookIt(_ agent: Agent, _ shown: Prompt) async -> Bool {
        for _ in 0..<12 {
            try? await Task.sleep(for: .milliseconds(500))
            if let s = await status(agent.address), s.state != "blocked" || s.since != agent.since { return true }
            if await prompt(agent.address) != shown { return true }
        }
        return false
    }

    static func choose(_ agent: Agent, shown: Prompt, index: Int) async -> Outcome {
        guard let keys = shown.keys(for: index) else { return .failed("that choice can't be pressed from here") }
        if case .changed(let why) = await check(agent, shown) { return .changed(why) }
        log("answer \(agent.address): \(shown.choices[index].label) (\(keys.joined(separator: " ")))")
        guard await press(agent.address, keys) else { return .failed("hc couldn't press the key") }
        return await tookIt(agent, shown) ? .sent : .failed("it didn't take the answer: open it to see")
    }

    /// A typed reply: into "Type something else" for a question; for a permission, refuse it and send the text instead.
    static func reply(_ agent: Agent, shown: Prompt, text: String) async -> Outcome {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return .failed("nothing to send") }
        if case .changed(let why) = await check(agent, shown) { return .changed(why) }
        if let own = shown.typeOwn, let keys = shown.keys(for: own) {
            log("answer \(agent.address): typed reply")
            guard await press(agent.address, keys) else { return .failed("hc couldn't press the key") }
            var ready = false
            for _ in 0..<6 {
                try? await Task.sleep(for: .milliseconds(250))
                if let p = await prompt(agent.address), p.title == shown.title, p.cursor == own { ready = true; break }
            }
            guard ready else { return .failed("its reply box didn't open: open it to see") }
            let (code, _) = await Tools.run(Tools.hc, ["send", "--force", agent.address, text])
            guard code == 0 else { return .failed("hc couldn't type the reply") }
            return await tookIt(agent, shown) ? .sent : .failed("it didn't take the reply: open it to see")
        }
        guard agent.kind == "permission", shown.numbered else { return .failed("this one can't take a typed reply") }
        log("answer \(agent.address): refused with a typed reply")
        guard await press(agent.address, ["esc"]) else { return .failed("hc couldn't press the key") }
        var free = false
        for _ in 0..<12 {
            try? await Task.sleep(for: .milliseconds(250))
            if let s = await status(agent.address), s.state != "blocked" { free = true; break }
        }
        guard free else { return .failed("it's still asking: open it to see") }
        let (code, _) = await Tools.run(Tools.hc, ["send", agent.address, text], timeout: 75)
        return code == 0 ? .sent : .failed("it said no, but the reply didn't go in: open it to see")
    }
}
