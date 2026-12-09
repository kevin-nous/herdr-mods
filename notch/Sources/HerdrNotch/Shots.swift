// SPDX-License-Identifier: GPL-3.0-or-later
// `--shot <dir>`: the island's states drawn over a made-up top of screen, light and dark, for judging the look
// without touching the real screen.

import AppKit
import NotchCore
import SwiftUI

@MainActor
enum Shots {
    struct Screen {
        var name: String
        var geometry: Geometry
    }

    static func save(to dir: String, fixture: [String]) {
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        let screens = [
            Screen(name: "desk", geometry: Geometry(notch: CGSize(width: 190, height: 25), hasNotch: false)),
            Screen(name: "laptop", geometry: Geometry(notch: CGSize(width: 185, height: 32), hasNotch: true)),
        ]
        for screen in screens {
            for dark in [false, true] {
                for state in ["closed", "peek", "open"] {
                    let island = Island(fixture: fixture)
                    island.start()
                    switch state {
                    case "peek":
                        if let a = island.agents.first(where: { $0.lane == .needsYou }) { island.peek(a.address) }
                    case "open": island.open()
                    default: break
                    }
                    let scene = Scene(island: island, geometry: screen.geometry, dark: dark)
                    let r = ImageRenderer(content: scene)
                    r.scale = 2
                    guard let image = r.nsImage, let tiff = image.tiffRepresentation,
                          let rep = NSBitmapImageRep(data: tiff), let png = rep.representation(using: .png, properties: [:])
                    else { continue }
                    let path = "\(dir)/\(screen.name)-\(state)-\(dark ? "dark" : "light").png"
                    try? png.write(to: URL(fileURLWithPath: path))
                    print(path)
                }
            }
        }
    }

    /// A top of screen: wallpaper, the menu bar, and the island over it.
    struct Scene: View {
        @ObservedObject var island: Island
        let geometry: Geometry
        let dark: Bool

        var body: some View {
            ZStack(alignment: .top) {
                LinearGradient(colors: dark ? [Color(white: 0.16), Color(white: 0.08)]
                                            : [Color(red: 0.80, green: 0.86, blue: 0.93), Color(red: 0.93, green: 0.90, blue: 0.86)],
                               startPoint: .top, endPoint: .bottom)
                HStack(spacing: 18) {
                    Image(systemName: "apple.logo")
                    Text("Safari").fontWeight(.bold)
                    Text("File"); Text("Edit"); Text("View"); Text("History")
                    Spacer()
                    Image(systemName: "wifi"); Image(systemName: "battery.75percent")
                    Text("Wed 9 Dec 23:40")
                }
                .font(.system(size: 13))
                .foregroundStyle(dark ? Color.white.opacity(0.9) : Color.black.opacity(0.85))
                .padding(.horizontal, 14)
                .frame(height: geometry.notch.height)
                .background(dark ? Color.black.opacity(0.35) : Color.white.opacity(0.55))
                IslandView(island: island, geometry: geometry, onOpen: { _ in })
                    .frame(width: Geometry.window.width, height: Geometry.window.height)
            }
            .frame(width: 1100, height: island.mode == .open ? Geometry.window.height + 20 : 110, alignment: .top)
            .clipped()
            .environment(\.colorScheme, dark ? .dark : .light)
            .environment(\.forShot, true)
        }
    }
}
