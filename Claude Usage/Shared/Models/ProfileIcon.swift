//
//  ProfileIcon.swift
//  Claude Usage
//
//  The glyph a profile shows in its menu bar circle, popover badge and
//  Settings row. Persisted on `Profile` as the `iconId` string so an unknown
//  id (written by a newer app version) degrades to the provider logo.
//

import Foundation

enum ProfileIcon: Hashable {
    /// The provider's mark (asset, else its SF Symbol fallback). The default.
    case providerLogo
    /// The first letter of the profile name — the look before profile icons.
    case initial
    /// One of the curated monochrome SF Symbols.
    case symbol(ProfileIconSymbol)

    static let `default`: ProfileIcon = .providerLogo

    /// Every choice in picker order.
    static let allChoices: [ProfileIcon] =
        [.providerLogo, .initial] + ProfileIconSymbol.allCases.map { .symbol($0) }

    // MARK: - Persistence

    private static let logoId = "logo"
    private static let initialId = "initial"
    private static let symbolPrefix = "symbol:"

    var id: String {
        switch self {
        case .providerLogo: return Self.logoId
        case .initial: return Self.initialId
        case .symbol(let s): return Self.symbolPrefix + s.rawValue
        }
    }

    /// Parses a stored id. `nil`, empty or unknown ids give the default.
    init(id: String?) {
        guard let id else { self = .default; return }
        switch id {
        case Self.logoId: self = .providerLogo
        case Self.initialId: self = .initial
        default:
            if id.hasPrefix(Self.symbolPrefix),
               let s = ProfileIconSymbol(rawValue: String(id.dropFirst(Self.symbolPrefix.count))) {
                self = .symbol(s)
            } else {
                self = .default
            }
        }
    }
}

/// Curated SF Symbols offered by the icon picker. All exist on macOS 13
/// (the deployment target); `ProfileIconTests` checks that each resolves.
/// Raw values are persisted: never rename them, only add new cases.
enum ProfileIconSymbol: String, CaseIterable {
    case work, home, leisure, study, school, sideProject, personal
    case favourite, fast, nature, travel, team, client, code

    var systemName: String {
        switch self {
        case .work: return "briefcase.fill"
        case .home: return "house.fill"
        case .leisure: return "gamecontroller.fill"
        case .study: return "book.fill"
        case .school: return "graduationcap.fill"
        case .sideProject: return "hammer.fill"
        case .personal: return "heart.fill"
        case .favourite: return "star.fill"
        case .fast: return "bolt.fill"
        case .nature: return "leaf.fill"
        case .travel: return "airplane"
        case .team: return "person.2.fill"
        case .client: return "building.2.fill"
        case .code: return "terminal.fill"
        }
    }

    /// Short English label used as the picker tooltip.
    var label: String {
        switch self {
        case .work: return "Work"
        case .home: return "Home"
        case .leisure: return "Leisure"
        case .study: return "Study"
        case .school: return "School"
        case .sideProject: return "Side project"
        case .personal: return "Personal"
        case .favourite: return "Favourite"
        case .fast: return "Fast"
        case .nature: return "Nature"
        case .travel: return "Travel"
        case .team: return "Team"
        case .client: return "Client"
        case .code: return "Code"
        }
    }
}
