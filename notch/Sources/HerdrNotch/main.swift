// SPDX-License-Identifier: GPL-3.0-or-later
//
//   HerdrNotch                      the notch, fed by hc
//   HerdrNotch --fixture <file>     fed by a file of `hc events --json` lines instead (for trying it out)
//   HerdrNotch --live <t> [text]           attach to a terminal, type the text, print its screen and size, quit
//   HerdrNotch --shot <dir> --fixture <file>   save the closed, peek and open states as PNGs, light and dark, and quit

import AppKit
import Combine
import NotchCore
import SwiftUI

final class NotchPanel: NSPanel {
    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isFloatingPanel = true
        level = .statusBar
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        backgroundColor = .clear
        isOpaque = false
        hasShadow = false
        ignoresMouseEvents = true
        isMovable = false
        hidesOnDeactivate = false
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var island: Island!
    private let panel = NotchPanel()
    private var host: NSHostingView<ThemedIsland>?
    private let theme = Theme()
    private var geometry = Geometry(notch: CGSize(width: 190, height: 24), hasNotch: false)
    private var monitors: [Any] = []
    private var hoverOpen: DispatchWorkItem?
    private var leaveClose: DispatchWorkItem?

    func applicationDidFinishLaunching(_ note: Notification) {
        let args = CommandLine.arguments
        let fixture = value(after: "--fixture", in: args).flatMap { try? String(contentsOfFile: $0, encoding: .utf8) }
            .map { $0.split(separator: "\n").map(String.init) }
        if let i = args.firstIndex(of: "--answer"), i + 2 < args.count {
            Task {
                print(await Self.answerOnce(address: args[i + 1], with: args[i + 2]))
                NSApp.terminate(nil)
            }
            return
        }
        if let address = value(after: "--live", in: args) {
            let i = args.firstIndex(of: "--live")! + 2
            LiveCheck.run(address: address, text: i < args.count ? args[i] : nil)
            return
        }
        if let dir = value(after: "--shot", in: args) {
            Shots.save(to: dir, fixture: fixture ?? [])
            NSApp.terminate(nil)
            return
        }
        island = Island(fixture: fixture)
        island.start()
        theme.start()
        place()
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil,
                                               queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.place() }
        }
        watchMouse()
        island.$herdrInFront.receive(on: RunLoop.main).sink { [weak self] inFront in
            self?.setVisible(!inFront)
        }.store(in: &bag)
        // A closed island must hand the keyboard back, or typing in the app in front would land nowhere.
        island.$mode.receive(on: RunLoop.main).sink { [weak self] mode in
            if mode != .open, self?.panel.isKeyWindow == true { self?.panel.resignKey() }
        }.store(in: &bag)
    }

    private var bag = Set<AnyCancellable>()

    private static func answerOnce(address: String, with answer: String) async -> String {
        let (code, data) = await Tools.run(Tools.hc, ["get", address, "--json"])
        guard code == 0, let s = PaneStatus.from(data) else { return "no status" }
        if s.state == "done" || s.state == "idle" {
            let agent = Agent(address: address, name: address, machine: nil, place: nil, message: s.message,
                              state: s.state, kind: nil, since: s.since, isKevins: true, app: "claude-code")
            return "\(await Answer.message(agent, text: answer))"
        }
        guard s.state == "blocked" else { return "not waiting" }
        guard let shown = await Answer.prompt(address) else { return "no dialog on screen" }
        let agent = Agent(address: address, name: address, machine: nil, place: nil, message: s.message,
                          state: s.state, kind: s.message.hasPrefix("approve ") ? "permission" : "question",
                          since: s.since, isKevins: false, app: "claude-code")
        print("shown: \(shown.title) | \(shown.choices.map(\.label).joined(separator: " / ")) | cursor \(shown.cursor)")
        if CommandLine.arguments.contains("--pause") { try? await Task.sleep(for: .seconds(4)) }
        if let n = Int(answer), let i = shown.choices.firstIndex(where: { $0.number == n }) ?? (n >= 1 && n <= shown.choices.count ? n - 1 : nil) {
            return "\(await Answer.choose(agent, shown: shown, index: i))"
        }
        return "\(await Answer.reply(agent, shown: shown, text: answer))"
    }

    private func value(after flag: String, in args: [String]) -> String? {
        guard let i = args.firstIndex(of: flag), i + 1 < args.count else { return nil }
        return args[i + 1]
    }

    private func place() {
        guard let screen = NSScreen.screens.first else { return }
        geometry = Geometry.of(screen)
        let size = geometry.window
        let frame = NSRect(x: screen.frame.midX - size.width / 2, y: screen.frame.maxY - size.height,
                           width: size.width, height: size.height)
        let view = ThemedIsland(island: island, theme: theme, geometry: geometry) { address in
            Task { await Herdr.open(address) }
        }
        if let host {
            host.rootView = view
        } else {
            let h = NSHostingView(rootView: view)
            h.sizingOptions = []
            host = h
            panel.contentView = h
        }
        panel.setFrame(frame, display: true)
        setVisible(!island.herdrInFront)
    }

    private func setVisible(_ visible: Bool) {
        if visible {
            panel.orderFrontRegardless()
        } else {
            hoverOpen?.cancel()
            hoverOpen = nil
            leaveClose?.cancel()
            leaveClose = nil
            if island.watching != nil { island.close() }
            panel.ignoresMouseEvents = true
            panel.orderOut(nil)
        }
    }

    private func islandRect(margin: CGFloat = 0) -> NSRect {
        let size: CGSize
        switch island.mode {
        case .closed: size = geometry.closed(island.summary)
        case .peek: size = geometry.peek(island.summary)
        case .open where island.watching != nil:
            size = geometry.live
        case .open:
            size = CGSize(width: Geometry.openWidth, height: geometry.openHeight(island.agents, island.prompts, replyingTo: island.replyingTo,
                                                                             notices: island.recentNotices.count))
        }
        let f = panel.frame
        return NSRect(x: f.midX - size.width / 2 - margin, y: f.maxY - size.height - margin,
                      width: size.width + margin * 2, height: size.height + margin)
    }

    private func watchMouse() {
        let moved: (NSEvent?) -> Void = { [weak self] _ in
            MainActor.assumeIsolated { self?.mouseMoved() }
        }
        if let m = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged], handler: moved) { monitors.append(m) }
        if let m = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged], handler: { e in moved(e); return e }) {
            monitors.append(m)
        }
        if let m = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown], handler: { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.island.mode == .open, !self.islandRect().contains(NSEvent.mouseLocation) else { return }
                self.island.close()
                self.panel.ignoresMouseEvents = true
            }
        }) { monitors.append(m) }
        if let m = NSEvent.addLocalMonitorForEvents(matching: [.keyDown], handler: { [weak self] e in
            if MainActor.assumeIsolated({ self?.island.watching != nil }), e.modifierFlags.intersection(.deviceIndependentFlagsMask).subtracting(.capsLock) == .command,
               let v = MainActor.assumeIsolated({ LiveTerminal.Coordinator.current }) {
                switch e.charactersIgnoringModifiers {
                case "v": v.paste(e); return nil
                // Copying with nothing selected would empty the clipboard.
                case "c": if v.selectionActive { v.copy(e) }; return nil
                default: break
                }
            }
            // Esc in a live terminal is the agent's (it stops Claude); the island closes on a click outside.
            if e.keyCode == 53, MainActor.assumeIsolated({ self?.island.watching == nil }) {
                MainActor.assumeIsolated { self?.island.close(); self?.panel.ignoresMouseEvents = true }
                return nil
            }
            return e
        }) { monitors.append(m) }
        if let m = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown], handler: { [weak self] e in
            MainActor.assumeIsolated {
                guard let self, self.island.mode != .open, self.islandRect().contains(NSEvent.mouseLocation) else { return }
                self.island.open()
            }
            return e
        }) { monitors.append(m) }
    }

    private func mouseMoved() {
        guard panel.isVisible else { return }
        let p = NSEvent.mouseLocation
        let inside = islandRect().contains(p)
        panel.ignoresMouseEvents = !inside
        switch island.mode {
        case .open:
            if islandRect(margin: 12).contains(p) || island.holding {
                leaveClose?.cancel()
                leaveClose = nil
            } else if leaveClose == nil {
                let w = DispatchWorkItem { [weak self] in
                    MainActor.assumeIsolated {
                        self?.island.close()
                        self?.panel.ignoresMouseEvents = true
                        self?.leaveClose = nil
                    }
                }
                leaveClose = w
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: w)
            }
        case .closed, .peek:
            if inside, hoverOpen == nil {
                let w = DispatchWorkItem { [weak self] in
                    MainActor.assumeIsolated {
                        guard let self else { return }
                        self.hoverOpen = nil
                        if self.islandRect().contains(NSEvent.mouseLocation) { self.island.open() }
                    }
                }
                hoverOpen = w
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.2, execute: w)
            } else if !inside {
                hoverOpen?.cancel()
                hoverOpen = nil
            }
        }
    }
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    app.run()
}
