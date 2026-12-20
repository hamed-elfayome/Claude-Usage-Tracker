import XCTest
import AppKit
@testable import Claude_Usage

/// Multi-profile status items are pinned to their image width, and changing a
/// pinned length between refreshes is what crashes macOS 26 (see
/// StatusBarUIManager). So every multi-profile image must keep one width
/// whatever the usage numbers and pace are.
@MainActor
final class MenuBarItemLengthTests: XCTestCase {

    /// Kept alive for the whole run: deallocating a MenuBarIconRenderer in the
    /// test host aborts in the Swift runtime's main-actor deinit back-deploy.
    private static let renderer = MenuBarIconRenderer()

    private let percentages: [Double] = [0, 5, 45, 100]
    private let paces: [PaceStatus?] = [nil, .comfortable, .runaway]

    func testStableLengthIsTheImageWidthRoundedUp() {
        XCTAssertEqual(MenuBarItemLength.stable(imageWidth: 24), 24)
        XCTAssertEqual(MenuBarItemLength.stable(imageWidth: 23.2), 24)
        XCTAssertEqual(MenuBarItemLength.stable(imageWidth: 16), 16)
    }

    private func assertSingleWidth(_ name: String, _ make: (Double, PaceStatus?) -> NSImage,
                                   file: StaticString = #filePath, line: UInt = #line) {
        var widths = Set<CGFloat>()
        for pct in percentages {
            for pace in paces {
                widths.insert(make(pct, pace).size.width)
            }
        }
        XCTAssertEqual(widths.count, 1, "\(name) width changes with data: \(widths.sorted())", file: file, line: line)
    }

    func testEveryMultiProfileStyleHasADataIndependentWidth() {
        let r = Self.renderer
        let glyph = ProfileGlyph(icon: .providerLogo, provider: .anthropic, name: "Work")
        for showPace in [false, true] {
            for showWeek in [false, true] {
                for name in [nil, "Work"] as [String?] {
                    let tag = "pace=\(showPace) week=\(showWeek) label=\(name != nil)"
                    assertSingleWidth("concentric \(tag)") { pct, pace in
                        r.createConcentricIcon(sessionPercentage: pct, weekPercentage: pct, sessionStatus: .safe, weekStatus: .safe,
                                               profileGlyph: glyph, monochromeMode: false, isDarkMode: true,
                                               sessionPaceStatus: showPace ? pace : nil, weekPaceStatus: showPace ? pace : nil,
                                               showPaceMarker: showPace, showWeek: showWeek)
                    }
                    assertSingleWidth("concentric+label \(tag)") { pct, pace in
                        r.createConcentricIconWithLabel(sessionPercentage: pct, weekPercentage: pct, sessionStatus: .safe, weekStatus: .safe,
                                                        profileName: "Work", monochromeMode: false, isDarkMode: true,
                                                        sessionPaceStatus: showPace ? pace : nil, weekPaceStatus: showPace ? pace : nil,
                                                        showPaceMarker: showPace, showWeek: showWeek)
                    }
                    assertSingleWidth("progress \(tag)") { pct, pace in
                        r.createMultiProfileProgressBar(sessionPercentage: pct, weekPercentage: showWeek ? pct : nil,
                                                        sessionStatus: .safe, weekStatus: .safe, profileName: name,
                                                        monochromeMode: false, isDarkMode: true,
                                                        sessionPaceStatus: showPace ? pace : nil, weekPaceStatus: showPace ? pace : nil,
                                                        showPaceMarker: showPace)
                    }
                    assertSingleWidth("compact \(tag)") { pct, pace in
                        r.createCompactDot(percentage: pct, status: .safe, profileGlyph: name != nil ? glyph : nil,
                                           monochromeMode: false, isDarkMode: true,
                                           paceStatus: showPace ? pace : nil, showPaceMarker: showPace)
                    }
                    assertSingleWidth("percentage \(tag)") { pct, pace in
                        r.createMultiProfilePercentage(sessionPercentage: pct, weekPercentage: showWeek ? pct : nil,
                                                       sessionStatus: .safe, weekStatus: .safe, profileName: name,
                                                       monochromeMode: false, isDarkMode: true,
                                                       sessionPaceStatus: showPace ? pace : nil, weekPaceStatus: showPace ? pace : nil,
                                                       showPaceMarker: showPace)
                    }
                }
            }
        }
    }

    /// Review fix: a weekly-only reading (or the first, empty one) must not change
    /// a percentage item's width when Show Week is on.
    func testPercentageWidthDoesNotDependOnWhetherTheReadingHasAWeek() {
        let r = Self.renderer
        let withWeek = r.createMultiProfilePercentage(sessionPercentage: 4, weekPercentage: 12, sessionStatus: .safe, weekStatus: .safe,
                                                      profileName: "W", monochromeMode: false, isDarkMode: true, reserveWeekWidth: true)
        let weeklyOnly = r.createMultiProfilePercentage(sessionPercentage: 8, weekPercentage: nil, sessionStatus: .safe, weekStatus: .safe,
                                                        profileName: "Work", monochromeMode: false, isDarkMode: true, reserveWeekWidth: true)
        XCTAssertEqual(withWeek.size.width, weeklyOnly.size.width)
    }
}
