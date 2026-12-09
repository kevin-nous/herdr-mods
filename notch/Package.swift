// swift-tools-version:5.9
// SPDX-License-Identifier: GPL-3.0-or-later

import PackageDescription

let package = Package(
    name: "HerdrNotch",
    platforms: [.macOS(.v14)],
    targets: [
        // What the notch knows about agents, from hc's feed: no AppKit, so it is tested on its own.
        .target(name: "NotchCore", path: "Sources/NotchCore"),
        .executableTarget(name: "HerdrNotch", dependencies: ["NotchCore"], path: "Sources/HerdrNotch"),
        .testTarget(name: "NotchCoreTests", dependencies: ["NotchCore"], path: "Tests/NotchCoreTests"),
    ]
)
