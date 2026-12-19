import XCTest
import AppKit
@testable import Claude_Usage

/// Per-profile icon: the stored `iconId` must decode tolerantly (a throw wipes
/// the whole profile list), and every choice must resolve to an image on the
/// running macOS so the menu bar never draws an empty circle.
@MainActor
final class ProfileIconTests: XCTestCase {

    private func decodeProfile(extraFields: String = "") throws -> Profile {
        let json = """
        {
            "id": "11111111-2222-3333-4444-555555555555",
            "name": "Work"\(extraFields.isEmpty ? "" : ",")
            \(extraFields)
        }
        """
        return try JSONDecoder().decode(Profile.self, from: Data(json.utf8))
    }

    // MARK: - Decoding

    func testMissingIconDefaultsToProviderLogo() throws {
        let profile = try decodeProfile()
        XCTAssertNil(profile.iconId)
        XCTAssertEqual(profile.icon, .providerLogo)
    }

    func testMalformedIconDegradesToProviderLogo() throws {
        let profile = try decodeProfile(extraFields: "\"iconId\": 42")
        XCTAssertEqual(profile.icon, .providerLogo, "malformed icon must degrade, not throw")
    }

    func testUnknownIconDegradesButIsPreserved() throws {
        let profile = try decodeProfile(extraFields: "\"iconId\": \"symbol:from-the-future\"")
        XCTAssertEqual(profile.icon, .providerLogo)
        // Round-trips unchanged so a newer app version keeps its choice.
        let reencoded = try JSONDecoder().decode(Profile.self, from: JSONEncoder().encode(profile))
        XCTAssertEqual(reencoded.iconId, "symbol:from-the-future")
    }

    func testKnownIconsDecode() throws {
        XCTAssertEqual(try decodeProfile(extraFields: "\"iconId\": \"initial\"").icon, .initial)
        XCTAssertEqual(try decodeProfile(extraFields: "\"iconId\": \"symbol:home\"").icon, .symbol(.home))
    }

    func testEveryChoiceRoundTrips() throws {
        for icon in ProfileIcon.allChoices {
            var profile = Profile(name: "P")
            profile.icon = icon
            let decoded = try JSONDecoder().decode(Profile.self, from: JSONEncoder().encode(profile))
            XCTAssertEqual(decoded.icon, icon, "\(icon.id) did not round-trip")
        }
    }

    func testDefaultIconIsNotWritten() throws {
        var profile = Profile(name: "P")
        profile.icon = .providerLogo
        XCTAssertNil(profile.iconId)
        let json = String(data: try JSONEncoder().encode(profile), encoding: .utf8)!
        XCTAssertFalse(json.contains("iconId"))
    }

    func testChoiceIdsAreUnique() {
        let ids = ProfileIcon.allChoices.map(\.id)
        XCTAssertEqual(Set(ids).count, ids.count)
    }

    // MARK: - Images

    func testEverySymbolExistsOnThisMacOS() {
        for symbol in ProfileIconSymbol.allCases {
            XCTAssertNotNil(NSImage(systemSymbolName: symbol.systemName, accessibilityDescription: nil),
                            "\(symbol.systemName) is missing")
        }
    }

    func testEverySymbolHasALocalisedLabel() {
        for symbol in ProfileIconSymbol.allCases {
            XCTAssertFalse(symbol.label.hasPrefix("profile_icon."), "\(symbol.rawValue) has no Localizable.strings entry")
        }
        XCTAssertFalse("profile_icon.logo".localized(with: "Claude").hasPrefix("profile_icon."))
    }

    func testEveryProviderLogoResolves() {
        for provider in Provider.allCases {
            XCTAssertNotNil(ProfileIconImage.providerLogo(for: provider), "\(provider) has no logo")
        }
    }

    func testShippedProviderLogoAssetsExist() {
        // Only the marks this app ships; other providers use their SF Symbol fallback.
        for name in ["ProviderLogoAnthropic", "ProviderLogoOpenAI"] {
            XCTAssertNotNil(NSImage(named: name), "asset \(name) missing from Assets.xcassets")
        }
    }

    func testInitialHasNoImage() {
        XCTAssertNil(ProfileIconImage.image(for: .initial, provider: .anthropic))
        XCTAssertEqual(ProfileIconImage.initial(of: " work"), "W")
    }

    // MARK: - Rendering

    /// Kept alive for the whole run: deallocating a MenuBarIconRenderer in the
    /// test host aborts in the Swift runtime's main-actor deinit back-deploy.
    private static let renderer = MenuBarIconRenderer()

    func testConcentricIconKeepsItsSizeForEveryGlyph() {
        let renderer = Self.renderer
        for icon in ProfileIcon.allChoices {
            for showWeek in [true, false] {
                let image = renderer.createConcentricIcon(
                    sessionPercentage: 40, weekPercentage: 60,
                    sessionStatus: .safe, weekStatus: .safe,
                    profileGlyph: ProfileGlyph(icon: icon, provider: .anthropic, name: "Work"),
                    monochromeMode: false, isDarkMode: true,
                    showWeek: showWeek
                )
                XCTAssertEqual(image.size, NSSize(width: 24, height: 24))
            }
        }
    }
}
