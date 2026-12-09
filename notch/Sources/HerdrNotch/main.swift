// SPDX-License-Identifier: GPL-3.0-or-later
// The app: one borderless panel at the top centre of the menu-bar screen, taking the mouse only over the island.
//
//   HerdrNotch                      the notch, fed by hc
//   HerdrNotch --fixture <file>     fed by a file of `hc events --json` lines instead (for trying it out)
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

    // Keys reach it (Esc) once clicked, without bringing the app forward.
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var island: Island!
    private let panel = NotchPanel()
    private var host: NSHostingView<IslandView>?
    private var geometry = Geometry(notch: CGSize(width: 190, height: 24), hasNotch: false)
    private var monitors: [Any] = []
    private var hoverOpen: DispatchWorkItem?
    private var leaveClose: DispatchWorkItem?

    func applicationDidFinishLaunching(_ note: Notification) {
        let args = CommandLine.arguments
        let fixture = value(after: "--fixture", in: args).flatMap { try? String(contentsOfFile: $0, encoding: .utf8) }
            .map { $0.split(separator: "\n").map(String.init) }
        if let dir = value(after: "--shot", in: args) {
            Shots.save(to: dir, fixture: fixture ?? [])
            NSApp.terminate(nil)
            return
        }
        island = Island(fixture: fixture)
        island.start()
        place()
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil,
                                               queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.place() }
        }
        watchMouse()
        // Show or hide with Herdr in front (rule 15).
        island.$herdrInFront.receive(on: RunLoop.main).sink { [weak self] inFront in
            self?.setVisible(!inFront)
        }.store(in: &bag)
    }

    private var bag = Set<AnyCancellable>()

    private func value(after flag: String, in args: [String]) -> String? {
        guard let i = args.firstIndex(of: flag), i + 1 < args.count else { return nil }
        return args[i + 1]
    }

    /// The menu-bar screen's top centre (rule 16).
    private func place() {
        guard let screen = NSScreen.screens.first else { return }
        geometry = Geometry.of(screen)
        let size = Geometry.window
        let frame = NSRect(x: screen.frame.midX - size.width / 2, y: screen.frame.maxY - size.height,
                           width: size.width, height: size.height)
        let view = IslandView(island: island, geometry: geometry) { address in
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
            panel.orderOut(nil)
        }
    }

    /// The island's rectangle on screen right now, with `margin` around it.
    private func islandRect(margin: CGFloat = 0) -> NSRect {
        let size: CGSize
        switch island.mode {
        case .closed: size = geometry.closed
        case .peek: size = geometry.peek
        case .open:
            size = CGSize(width: Geometry.openWidth, height: geometry.openHeight(island.agents))
        }
        let f = panel.frame
        return NSRect(x: f.midX - size.width / 2 - margin, y: f.maxY - size.height - margin,
                      width: size.width + margin * 2, height: size.height + margin)
    }

    /// Hover opens after a moment; leaving the open island closes it; a click outside or Esc closes it (rule 8).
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
            if e.keyCode == 53 {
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
            if islandRect(margin: 12).contains(p) {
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
