// swift-tools-version:5.9
// SPDX-License-Identifier: GPL-3.0-or-later

import PackageDescription

let package = Package(
    name: "HerdrNotch",
    platforms: [.macOS(.v14)],
    dependencies: [
        .package(url: "https://github.com/migueldeicaza/SwiftTerm", exact: "1.99.6"),
    ],
    targets: [
        .target(name: "NotchCore", path: "Sources/NotchCore"),
        .executableTarget(name: "HerdrNotch", dependencies: ["NotchCore", .product(name: "SwiftTerm", package: "SwiftTerm")],
                          path: "Sources/HerdrNotch"),
        .testTarget(name: "NotchCoreTests", dependencies: ["NotchCore"], path: "Tests/NotchCoreTests",
                    resources: [.copy("Screens"), .copy("Themes")]),
    ]
)
