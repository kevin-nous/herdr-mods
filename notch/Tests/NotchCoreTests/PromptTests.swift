// SPDX-License-Identifier: GPL-3.0-or-later

import NotchCore
import XCTest

final class PromptTests: XCTestCase {
    private func screen(_ name: String) throws -> String {
        let url = try XCTUnwrap(Bundle.module.url(forResource: name, withExtension: "txt", subdirectory: "Screens"))
        return try String(contentsOf: url, encoding: .utf8)
    }

    func testPermission() throws {
        for name in ["permission", "permission-mini"] {
            let p = try XCTUnwrap(Prompt.parse(screen: screen(name)), name)
            XCTAssertNil(p.header)
            XCTAssertEqual(p.title, "Do you want to proceed?")
            XCTAssertEqual(p.choices.map(\.number), [1, 2, 3, 4])
            XCTAssertEqual(p.choices.first?.label, "Yes")
            XCTAssertEqual(p.choices.last?.label, "No")
            XCTAssertEqual(p.cursor, 0)
            XCTAssertEqual(p.keys(for: 0), ["1"])
            XCTAssertEqual(p.keys(for: 3), ["4"])
            XCTAssertNil(p.typeOwn)
            XCTAssertFalse(p.isPlan)
        }
        XCTAssertEqual(try Prompt.parse(screen: screen("permission"))?.body, "touch /tmp/scratch/zz-test-p/x && echo done")
        XCTAssertEqual(try Prompt.parse(screen: screen("permission-mini"))?.body, "touch /tmp/zz-notch-test && echo done")
        XCTAssertNil(try Prompt.parse(screen: screen("question"))?.body)
    }

    func testRefusalSeen() throws {
        let dialog = try screen("permission")
        let idle = try screen("idle")
        let refusal = "⏺ Bash(touch x)\n  ⎿  Interrupted · What should Claude do instead?\n"
        let box = "\n" + idle.components(separatedBy: "\n").suffix(6).joined(separator: "\n")
        let refused = "⏺ Earlier work\n" + refusal + box
        XCTAssertTrue(Refusal.took(before: dialog, after: refused))
        // An older refusal high on screen doesn't count; a new one at the bottom does.
        let old = refusal + String(repeating: "⏺ more output\n", count: 20)
        XCTAssertFalse(Refusal.took(before: old + dialog, after: old + box))
        XCTAssertTrue(Refusal.took(before: old + dialog, after: old + refusal + box))
        // Allowed somewhere else: the command ran, so no new refusal line.
        XCTAssertFalse(Refusal.took(before: old + dialog, after: old + "⏺ Bash(touch x)\n  ⎿  done\n" + box))
        // Still showing the dialog: not refused yet.
        XCTAssertFalse(Refusal.took(before: dialog, after: refusal + dialog))
    }

    func testCommandGutterIsDropped() throws {
        let perm = try screen("permission")
        let gutter = perm.replacingOccurrences(of: " touch /tmp/scratch/zz-test-p/x && echo done",
                                               with: " │ touch /tmp/scratch/zz-test-p/x && echo done")
        XCTAssertNotEqual(gutter, perm)
        XCTAssertEqual(Prompt.parse(screen: gutter)?.body, Prompt.parse(screen: perm)?.body)
    }

    func testLongCommandIsNotOffered() throws {
        let perm = try screen("permission")
        let long = (1...45).map { "  line \($0)" }.joined(separator: "\n")
        let tall = perm.replacingOccurrences(of: " touch /tmp/scratch/zz-test-p/x && echo done", with: long)
        XCTAssertNotEqual(tall, perm)
        XCTAssertNil(Prompt.parse(screen: tall))
    }

    func testPlanApproval() {
        let s = """
         Would you like to proceed?

         ❯ 1. Yes, and auto-accept edits
           2. Yes, and manually approve edits
           3. No, keep planning

         ctrl+g to edit in Vim · esc to cancel
        """
        XCTAssertEqual(Prompt.parse(screen: s)?.isPlan, true)
        XCTAssertEqual(try Prompt.parse(screen: screen("permission"))?.isPlan, false)
    }

    func testQuestion() throws {
        let p = try XCTUnwrap(Prompt.parse(screen: screen("question")))
        XCTAssertEqual(p.header, "Ask · Colour")
        XCTAssertEqual(p.title, "Which colour do you prefer?")
        XCTAssertEqual(p.choices.map(\.label), ["Red", "Green", "Blue", "Type something else"])
        XCTAssertEqual(p.choices[0].detail, "Red as your colour.")
        XCTAssertNil(p.choices[3].detail)
        XCTAssertEqual(p.typeOwn, 3)
        XCTAssertEqual(p.keys(for: 2), ["3"])
    }

    func testTwoQuestionsMoveOn() throws {
        let first = try XCTUnwrap(Prompt.parse(screen: screen("two-questions")))
        let second = try XCTUnwrap(Prompt.parse(screen: screen("two-questions-second")))
        let submit = try XCTUnwrap(Prompt.parse(screen: screen("two-questions-submit")))
        XCTAssertEqual(first.title, "Which colour do you prefer?")
        XCTAssertEqual(second.title, "Which size?")
        XCTAssertEqual(second.header, "Ask  Colour ✔   Size   Submit")
        XCTAssertEqual(submit.title, "Colour:  Green\nSize:    Small")
        XCTAssertEqual(submit.choices.map(\.label), ["Submit answers", "Cancel"])
        XCTAssertNotEqual(first, second)
    }

    func testTrustIsWalkedWithArrows() throws {
        let p = try XCTUnwrap(Prompt.parse(screen: screen("trust")))
        XCTAssertEqual(p.choices.map(\.label), ["No, exit", "Yes, I trust this folder and its repository"])
        XCTAssertFalse(p.numbered)
        XCTAssertEqual(p.cursor, 0)
        XCTAssertEqual(p.title, "Saying yes trusts that whole repository, including anything added there later, and its settings can run commands.")
        XCTAssertEqual(p.keys(for: 0), ["enter"])
        XCTAssertEqual(p.keys(for: 1), ["down", "enter"])
    }

    func testCursorMovedIsADifferentPrompt() throws {
        let typing = try XCTUnwrap(Prompt.parse(screen: screen("typing")))
        XCTAssertTrue(typing.typing)
        XCTAssertFalse(try XCTUnwrap(Prompt.parse(screen: screen("question"))).typing)
        XCTAssertEqual(typing.cursor, 2)
        XCTAssertEqual(typing.typeOwn, 2)
        XCTAssertEqual(typing.choices.map(\.number), [1, 2, 3])
    }

    func testNoDialog() throws {
        XCTAssertNil(Prompt.parse(screen: try screen("idle")))
        XCTAssertNil(Prompt.parse(screen: ""))
        let stale = try screen("permission") + "\n❯ \n  ⏵⏵ auto mode on (shift+tab to cycle)\n"
        XCTAssertNil(Prompt.parse(screen: stale))
    }

    func testCheckboxesAreLeftToHerdr() {
        let s = """
          Ask · Toppings
          Which toppings?
          ❯ 1. [ ] Cheese
            2. [ ] Ham
          ↑/↓ to navigate · space to toggle · enter to submit · esc to cancel
        """
        XCTAssertNil(Prompt.parse(screen: s))
    }

    func testGuard() throws {
        let shown = try XCTUnwrap(Prompt.parse(screen: screen("two-questions")))
        let msg = "answer: Which colour do you prefer? (Red · Green · Blue)"
        let blocked = PaneStatus(state: "blocked", message: msg, since: 100)
        let same = try screen("two-questions")
        XCTAssertEqual(Guard.check(shown: shown, since: 100, message: msg, now: blocked, screen: same), .go)
        let moved = try screen("two-questions-second")
        XCTAssertNotEqual(Guard.check(shown: shown, since: 100, message: msg, now: blocked, screen: moved), .go)
        XCTAssertNotEqual(Guard.check(shown: shown, since: 100, message: msg,
                                      now: PaneStatus(state: "working", message: "", since: 101), screen: same), .go)
        XCTAssertNotEqual(Guard.check(shown: shown, since: 100, message: msg,
                                      now: PaneStatus(state: "blocked", message: msg, since: 102), screen: same), .go)
        XCTAssertNotEqual(Guard.check(shown: shown, since: 100, message: msg, now: nil, screen: same), .go)
        let perm = try screen("permission")
        let shownPerm = try XCTUnwrap(Prompt.parse(screen: perm))
        let other = perm.replacingOccurrences(of: "zz-test-p/x && echo done", with: "zz-test-p/y && echo done")
        let pmsg = "approve Bash: touch"
        XCTAssertEqual(Guard.check(shown: shownPerm, since: 5, message: pmsg,
                                   now: PaneStatus(state: "blocked", message: pmsg, since: 5), screen: perm), .go)
        XCTAssertNotEqual(Guard.check(shown: shownPerm, since: 5, message: pmsg,
                                      now: PaneStatus(state: "blocked", message: pmsg, since: 5), screen: other), .go)
        XCTAssertNotEqual(Guard.check(shown: shown, since: nil, message: msg,
                                      now: PaneStatus(state: "blocked", message: msg, since: nil), screen: same), .go)
        XCTAssertNotEqual(Guard.check(shown: shown, since: 100, message: msg, now: blocked, screen: nil), .go)
    }

    func testStatusFromHc() {
        let get = #"{"address":"t37z","status":{"app":"claude-code","kind":"permission","msg":"approve Bash: ls","state":"blocked"},"status_ms":1796897633023}"#
        XCTAssertEqual(PaneStatus.from(Data(get.utf8)),
                       PaneStatus(state: "blocked", message: "approve Bash: ls", since: 1796897633023))
        XCTAssertEqual(PaneStatus.screen(Data(#"{"complete":true,"how":"screen","text":"a\nb"}"#.utf8)), "a\nb")
        XCTAssertNil(PaneStatus.from(Data("nope".utf8)))
    }
}
