// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import NotchCore
import SwiftTerm
import SwiftUI

/// The terminal colours of Herdr's theme; nil on the black island, which keeps SwiftTerm's own.
struct TermColors: Equatable {
    var ansi: [HerdrTheme.RGB]
    var background: HerdrTheme.RGB
    var foreground: HerdrTheme.RGB
}

/// One agent's pane, live: `hc attach` in a terminal that takes the keyboard. While attached the pane takes this
/// view's size; detaching gives it back.
struct LiveTerminal: NSViewRepresentable {
    let address: String
    let colors: TermColors?
    var fontSize: CGFloat = 14
    let onEnd: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onEnd: onEnd) }

    func makeNSView(context: Context) -> LocalProcessTerminalView {
        let v = FocusedTerminalView(frame: CGRect(x: 0, y: 0, width: 480, height: 400))
        v.processDelegate = context.coordinator
        v.font = NSFont.monospacedSystemFont(ofSize: fontSize, weight: .regular)
        v.optionAsMetaKey = true
        paint(v)
        let env = Tools.environment.merging(["TERM": "xterm-256color", "COLORTERM": "truecolor"]) { _, new in new }
        v.startProcess(executable: Tools.hc, args: ["attach", "--history", "300", address], environment: env.map { "\($0.key)=\($0.value)" })
        context.coordinator.view = v
        Coordinator.live.add(context.coordinator)
        log("live: attached to \(address)")
        return v
    }

    func updateNSView(_ v: LocalProcessTerminalView, context: Context) {
        context.coordinator.onEnd = onEnd
        if context.coordinator.painted != colors { paint(v); context.coordinator.painted = colors }
        if v.font.pointSize != fontSize { v.font = NSFont.monospacedSystemFont(ofSize: fontSize, weight: .regular) }
    }

    static func dismantleNSView(_ v: LocalProcessTerminalView, coordinator: Coordinator) {
        coordinator.detach()
    }

    private func paint(_ v: LocalProcessTerminalView) {
        guard let c = colors else {
            v.nativeBackgroundColor = .black
            v.nativeForegroundColor = .white
            return
        }
        let swatch = { (x: HerdrTheme.RGB) in
            SwiftTerm.Color(red: UInt16(x.r * 65535), green: UInt16(x.g * 65535), blue: UInt16(x.b * 65535))
        }
        if c.ansi.count == 16 { v.installColors(c.ansi.map(swatch)) }
        v.nativeBackgroundColor = NSColor(red: c.background.r, green: c.background.g, blue: c.background.b, alpha: 1)
        v.nativeForegroundColor = NSColor(red: c.foreground.r, green: c.foreground.g, blue: c.foreground.b, alpha: 1)
        v.caretColor = v.nativeForegroundColor
    }

    final class Coordinator: NSObject, LocalProcessTerminalViewDelegate {
        /// Every attach still open, so leaving the live view detaches without waiting for SwiftUI to drop it.
        @MainActor static var live = NSHashTable<Coordinator>.weakObjects()

        /// The terminal being watched, for copy and paste.
        /// Only the attach still running and holding the keyboard: one being detached may linger for a second.
        @MainActor static var current: LocalProcessTerminalView? {
            live.allObjects.first { !$0.ended && $0.view?.window?.firstResponder === $0.view }?.view
        }

        @MainActor static func detachAll() {
            for c in live.allObjects { c.detach() }
        }

        var onEnd: () -> Void
        weak var view: LocalProcessTerminalView?
        var painted: TermColors?
        private(set) var ended = false

        init(onEnd: @escaping () -> Void) { self.onEnd = onEnd }

        /// ctrl+\ is hc's own detach; a stuck attach is stopped a second later.
        func detach() {
            guard let v = view, let p = v.process, p.running, !ended else { return }
            ended = true
            p.send(data: [0x1c][...])
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { if p.running { p.terminate() } }
        }

        func sizeChanged(source: LocalProcessTerminalView, newCols: Int, newRows: Int) {}
        func setTerminalTitle(source: LocalProcessTerminalView, title: String) {}
        func hostCurrentDirectoryUpdate(source: TerminalView, directory: String?) {}

        func processTerminated(source: TerminalView, exitCode: Int32?) {
            log("live: detached (exit \(exitCode.map(String.init) ?? "?"))")
            let end = onEnd
            ended = true
            DispatchQueue.main.async { end() }
        }
    }
}

/// Takes the keyboard as soon as it is in the island's window.
final class FocusedTerminalView: LocalProcessTerminalView {
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard let w = window else { return }
        w.makeKey()
        w.makeFirstResponder(self)
    }
}

struct LivePanel: View {
    @Environment(\.palette) private var p
    @ObservedObject var island: Island
    let address: String
    let notch: CGSize
    let width: CGFloat
    let onOpen: (String) -> Void

    var body: some View {
        let side = max(0, (width - notch.width) / 2 - IslandShape.shoulderMax - 16)
        // Herdr's zoom, as the terminal's text has it.
        let z = p.fontSize / 14
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 0) {
                Button { island.watch(nil) } label: {
                    Label("All agents", systemImage: "chevron.left")
                        .font(.system(size: 12 * z, weight: .semibold))
                }
                .buttonStyle(.plain)
                .foregroundStyle(p.ink(0.85))
                .frame(width: side, alignment: .leading)
                Color.clear.frame(width: notch.width)
                Button { island.watch(nil); onOpen(address) } label: {
                    Label("Open in Herdr", systemImage: "arrow.up.forward.app")
                        .font(.system(size: 11.5 * z, weight: .semibold))
                }
                .buttonStyle(.plain)
                .foregroundStyle(p.ink(0.75))
                .frame(width: side, alignment: .trailing)
            }
            .frame(height: notch.height)
            if let a = island.agent(address) {
                HStack(spacing: 8) {
                    Badge(agent: a, size: 20 * z)
                    Text(a.name).font(.system(size: 13 * z, weight: .semibold)).foregroundStyle(p.ink).lineLimit(1)
                    if let m = a.machine { Tag(text: m, color: p.ink(0.75), size: 10 * z) }
                    Text(Rows.line(a)).font(.system(size: 11 * z)).foregroundStyle(p.lane(a)).lineLimit(1)
                    Spacer(minLength: 6)
                    HStack(spacing: 4) {
                        Text("ctrl \\")
                            .font(.system(size: 10.5 * z, weight: .semibold, design: .monospaced))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .overlay(RoundedRectangle(cornerRadius: 4).stroke(p.ink(0.5), lineWidth: 1))
                        Text("leaves")
                    }
                    .font(.system(size: 11 * z))
                    .foregroundStyle(p.ink(0.75))
                }
                .padding(.horizontal, 4)
            }
            LiveTerminal(address: address, colors: p.term, fontSize: p.fontSize) { if island.watching == address { island.watch(nil) } }
                .id(address)
                .padding(6)
                .background(p.term.map { Color($0.background) } ?? .black, in: RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(p.accent, lineWidth: 1.5))
                .padding(.bottom, 12)
        }
        .padding(.horizontal, IslandShape.shoulderMax + 6)
    }
}

/// `HerdrNotch --live <t> [text]`: the open island showing the terminal live, in a window of its own; it types the text
/// and Return, prints what hc reads on the pane and its size while attached and after, then quits.
enum LiveCheck {
    @MainActor
    static func run(address: String, text: String?) {
        let island = Island()
        let theme = Theme()
        island.start()
        theme.start()
        island.open()
        island.watch(address)
        let geometry = Geometry(notch: CGSize(width: 190, height: 24), hasNotch: false)
        let window = NSPanel(contentRect: NSRect(origin: CGPoint(x: 200, y: 120), size: geometry.window),
                             styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        window.backgroundColor = .clear
        window.isOpaque = false
        let host = NSHostingView(rootView: ThemedIsland(island: island, theme: theme, geometry: geometry) { _ in })
        window.contentView = host
        window.orderFrontRegardless()
        window.makeKey()
        log("window \(window.windowNumber)")
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(3))
            let view = find(in: host)
            if let text, let v = view { v.send(txt: text + "\r") }
            try? await Task.sleep(for: .seconds(Double(ProcessInfo.processInfo.environment["LIVE_HOLD"] ?? "2") ?? 2))
            print("while attached: \(await size(address))")
            let (_, screen) = await Tools.run(Tools.hc, ["read", address])
            let lines = String(decoding: screen, as: UTF8.self).split(separator: "\n").filter { !$0.allSatisfy(\.isWhitespace) }
            print(lines.suffix(6).joined(separator: "\n"))
            island.close()
            try? await Task.sleep(for: .seconds(1.5))
            print("after: \(await size(address))")
            NSApp.terminate(nil)
        }
    }

    private static func size(_ address: String) async -> String {
        let (_, data) = await Tools.run(Tools.hc, ["get", address, "--json"])
        let d = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        return "\(d?["cols"] ?? "?")x\(d?["rows"] ?? "?")"
    }

    private static func find(in v: NSView) -> LocalProcessTerminalView? {
        if let t = v as? LocalProcessTerminalView { return t }
        for s in v.subviews { if let t = find(in: s) { return t } }
        return nil
    }
}
