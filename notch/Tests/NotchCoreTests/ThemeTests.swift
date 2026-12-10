// SPDX-License-Identifier: GPL-3.0-or-later

import XCTest
@testable import NotchCore

final class ThemeTests: XCTestCase {
    func settings(_ appearance: String) -> Data {
        Data("{\"appearance\":\"\(appearance)\",\"theme\":{\"light\":\"ft-salmon\",\"dark\":\"graphite\"}}".utf8)
    }

    func testAppearancePicksTheTheme() {
        XCTAssertEqual(HerdrTheme.chosen(settings: settings("light"), macIsDark: true), "ft-salmon")
        XCTAssertEqual(HerdrTheme.chosen(settings: settings("dark"), macIsDark: false), "graphite")
        XCTAssertEqual(HerdrTheme.chosen(settings: settings("system"), macIsDark: true), "graphite")
        XCTAssertEqual(HerdrTheme.chosen(settings: settings("system"), macIsDark: false), "ft-salmon")
        XCTAssertNil(HerdrTheme.chosen(settings: Data("{}".utf8), macIsDark: false))
    }

    func testThemeFile() throws {
        let url = try XCTUnwrap(Bundle.module.url(forResource: "ft-salmon", withExtension: "json", subdirectory: "Themes"))
        let theme = try XCTUnwrap(HerdrTheme.parse(name: "ft-salmon", data: Data(contentsOf: url)))
        XCTAssertEqual(theme.colors["blocked"], HerdrTheme.RGB(hex: "#990f3d"))
        XCTAssertEqual(theme.colors["chrome"], HerdrTheme.RGB(hex: "#eac19d"))
        XCTAssertEqual(theme.ansi.count, 16)
        XCTAssertFalse(theme.isDark)
        XCTAssertNil(HerdrTheme.parse(name: "x", data: Data("[]".utf8)))
    }
}
