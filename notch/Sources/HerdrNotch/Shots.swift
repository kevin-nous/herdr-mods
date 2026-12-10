// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import NotchCore
import SwiftUI

@MainActor
enum Shots {
    struct Screen {
        var name: String
        var geometry: Geometry
    }

    static var salmon: Palette {
        let url = URL(fileURLWithPath: "../ft-salmon/themes/ft-salmon.json")
        guard let data = try? Data(contentsOf: url), let t = HerdrTheme.parse(name: "ft-salmon", data: data) else {
            FileHandle.standardError.write(Data("no ../ft-salmon/themes/ft-salmon.json here: run from notch/\n".utf8))
            exit(1)
        }
        return Palette(t)
    }

    static func save(to dir: String, fixture: [String]) {
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        let screens = [
            Screen(name: "desk", geometry: Geometry(notch: CGSize(width: 190, height: 25), hasNotch: false)),
            Screen(name: "laptop", geometry: Geometry(notch: CGSize(width: 185, height: 32), hasNotch: true)),
        ]
        for screen in screens {
            for dark in [false, true] {
                for state in ["closed", "peek", "open", "answering"] {
                    let island = Island(fixture: fixture)
                    island.start()
                    switch state {
                    case "peek":
                        if let a = island.agents.first(where: { $0.lane == .needsYou }) { island.peek(a.address) }
                    case "open": island.open()
                    case "answering":
                        island.open()
                        island.show(.sending, for: "t12")
                    default: break
                    }
                    let scene = Scene(island: island, geometry: screen.geometry, dark: dark,
                                      theme: Theme(palette: dark ? .island : salmon))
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

    struct Scene: View {
        @ObservedObject var island: Island
        let geometry: Geometry
        let dark: Bool
        let theme: Theme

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
                ThemedIsland(island: island, theme: theme, geometry: geometry, onOpen: { _ in })
                    .frame(width: geometry.window.width, height: geometry.window.height)
            }
            .frame(width: 1100, height: island.mode == .open ? geometry.window.height + 20 : 110, alignment: .top)
            .clipped()
            .environment(\.colorScheme, dark ? .dark : .light)
            .environment(\.forShot, true)
        }
    }
}
