// SPDX-License-Identifier: GPL-3.0-or-later
// Talking to hc and Herdr: the live feed, the machine list, and Open.

import AppKit
import Foundation

enum Tools {
    static var hc: String {
        if let p = ProcessInfo.processInfo.environment["HERDR_NOTCH_HC"], !p.isEmpty { return p }
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        for p in ["\(home)/.local/bin/hc", "/usr/local/bin/hc"] where FileManager.default.isExecutableFile(atPath: p) {
            return p
        }
        return "hc"
    }

    static var herdrApp: String {
        if let p = ProcessInfo.processInfo.environment["HERDR_NOTCH_HERDR_APP"], !p.isEmpty { return p }
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        if FileManager.default.isExecutableFile(atPath: "\(home)/.local/bin/herdr-app") { return "\(home)/.local/bin/herdr-app" }
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: Herdr.bundleID) {
            return url.appendingPathComponent("Contents/MacOS/Herdr").path
        }
        return "herdr-app"
    }

    /// The notch's own environment without a terminal's or an agent's (hc would take them as the caller).
    static var environment: [String: String] {
        ProcessInfo.processInfo.environment.filter { k, _ in
            !(k.hasPrefix("CLAUDE") || k.hasPrefix("HERDR_") || k.hasPrefix("HC_"))
        }
    }

    static func process(_ path: String, _ args: [String]) -> Process {
        let p = Process()
        if path.hasPrefix("/") {
            p.executableURL = URL(fileURLWithPath: path)
            p.arguments = args
        } else {
            p.executableURL = URL(fileURLWithPath: "/usr/bin/env")
            p.arguments = [path] + args
        }
        p.environment = environment
        return p
    }

    static func run(_ path: String, _ args: [String], timeout: TimeInterval = 15) async -> (Int32, Data) {
        await withCheckedContinuation { done in
            DispatchQueue.global(qos: .userInitiated).async {
                let p = process(path, args)
                let out = Pipe()
                p.standardOutput = out
                p.standardError = FileHandle.nullDevice
                do { try p.run() } catch { done.resume(returning: (-1, Data())); return }
                let timer = DispatchWorkItem { if p.isRunning { p.terminate() } }
                DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: timer)
                let data = out.fileHandleForReading.readDataToEndOfFile()
                p.waitUntilExit()
                timer.cancel()
                done.resume(returning: (p.terminationStatus, data))
            }
        }
    }
}

final class Feed {
    private var process: Process?
    private var buffer = Data()
    private var stopped = false
    private var delay: TimeInterval = 1
    private var generation = 0
    private let onLine: (String) -> Void
    private let onRestart: () -> Void

    init(onLine: @escaping (String) -> Void, onRestart: @escaping () -> Void) {
        self.onLine = onLine
        self.onRestart = onRestart
    }

    func start() {
        stopped = false
        launch()
    }

    func stop() {
        stopped = true
        generation += 1
        process?.terminate()
    }

    private func launch() {
        generation += 1
        let mine = generation
        let p = Tools.process(Tools.hc, ["events", "--json"])
        let out = Pipe()
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        // At end of file availableData keeps returning empty at once; without clearing it the handler spins.
        out.fileHandleForReading.readabilityHandler = { [weak self] h in
            let chunk = h.availableData
            if chunk.isEmpty { h.readabilityHandler = nil }
            DispatchQueue.main.async {
                guard let self, self.generation == mine else { return }
                self.take(chunk)
            }
        }
        p.terminationHandler = { [weak self] _ in
            DispatchQueue.main.async {
                guard let self, self.generation == mine else { return }
                self.ended()
            }
        }
        buffer = Data()
        do {
            try p.run()
            process = p
        } catch {
            out.fileHandleForReading.readabilityHandler = nil
            ended()
        }
    }

    private func take(_ chunk: Data) {
        guard !chunk.isEmpty else { return }
        delay = 1
        buffer.append(chunk)
        while let nl = buffer.firstIndex(of: 0x0A) {
            let line = buffer[buffer.startIndex..<nl]
            buffer.removeSubrange(buffer.startIndex...nl)
            if let s = String(data: line, encoding: .utf8), !s.isEmpty { onLine(s) }
        }
    }

    private func ended() {
        process = nil
        guard !stopped else { return }
        onRestart()
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self, !self.stopped else { return }
            self.launch()
        }
        delay = min(30, delay * 2)
    }
}

enum Herdr {
    static let bundleID = "dev.herdr.app"

    static func open(_ address: String) async {
        let focus = "{\"terminal\":\"\(address)\"}"
        let (code, data) = await Tools.run(Tools.herdrApp, ["do", "pane.focus", focus])
        let failed = code != 0 || String(data: data, encoding: .utf8)?.contains("\"error\"") == true
        if failed {
            _ = await Tools.run(Tools.herdrApp, ["do", "terminal.peek", focus])
        }
        await MainActor.run {
            _ = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first?.activate()
        }
    }
}
