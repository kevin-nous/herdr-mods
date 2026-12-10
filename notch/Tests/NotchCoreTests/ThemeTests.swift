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

    func testColourDecisions() throws {
        let url = try XCTUnwrap(Bundle.module.url(forResource: "ft-salmon", withExtension: "json", subdirectory: "Themes"))
        let salmon = try XCTUnwrap(HerdrTheme.parse(name: "ft-salmon", data: Data(contentsOf: url)))
        XCTAssertEqual(salmon.color("blocked", ansi: 1, light: "#000001", dark: "#000002"), HerdrTheme.RGB(hex: "#990f3d"))
        XCTAssertEqual(salmon.color("nope", ansi: 4, light: "#000001", dark: "#000002"), salmon.ansi[4])
        XCTAssertEqual(salmon.color("nope", ansi: nil, light: "#000001", dark: "#000002"), HerdrTheme.RGB(hex: "#000001"))
        XCTAssertEqual(salmon.tagHues, Array(salmon.ansi[2...6]))
        XCTAssertTrue(try XCTUnwrap(HerdrTheme.RGB(hex: "#990f3d")).wantsWhiteText)
        XCTAssertFalse(try XCTUnwrap(HerdrTheme.RGB(hex: "#ffc747")).wantsWhiteText)
        XCTAssertEqual(HerdrTheme.strength(0.45, dark: true), 0.45)
        XCTAssertEqual(HerdrTheme.strength(0.07, dark: false), 0.07)
        XCTAssertEqual(HerdrTheme.strength(0.4, dark: false), 0.61, accuracy: 0.001)
    }

    func testDarkThemeAndHex() throws {
        let dark = try XCTUnwrap(HerdrTheme.parse(name: "d", data: Data("{\"colors\":{\"chrome\":\"#101214\"}}".utf8)))
        XCTAssertTrue(dark.isDark)
        XCTAssertEqual(HerdrTheme.RGB(hex: "ff8000"), HerdrTheme.RGB(r: 1, g: 128.0 / 255, b: 0))
        XCTAssertEqual(HerdrTheme.RGB(hex: "#ff8000cc"), HerdrTheme.RGB(hex: "#ff8000"))
        XCTAssertNil(HerdrTheme.RGB(hex: "#fff"))
        XCTAssertNil(HerdrTheme.RGB(hex: "#zzzzzz"))
    }
}
