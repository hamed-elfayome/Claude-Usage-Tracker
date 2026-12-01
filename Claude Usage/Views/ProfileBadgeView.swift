//
//  ProfileBadgeView.swift
//  Claude Usage
//
//  A profile's glyph for SwiftUI: the chosen icon (provider logo or SF
//  Symbol) as a template image, or the profile's initials for `.initial`.
//  Colour comes from the caller's `foregroundColor`.
//

import SwiftUI

struct ProfileBadgeView: View {
    let icon: ProfileIcon
    let provider: Provider
    let name: String
    /// Side of the square the glyph is fitted into.
    var glyphSize: CGFloat = 12
    /// Font size for the initials of an `.initial` profile.
    var initialsFontSize: CGFloat = 8

    init(icon: ProfileIcon, provider: Provider, name: String, glyphSize: CGFloat = 12, initialsFontSize: CGFloat = 8) {
        self.icon = icon
        self.provider = provider
        self.name = name
        self.glyphSize = glyphSize
        self.initialsFontSize = initialsFontSize
    }

    init(profile: Profile, glyphSize: CGFloat = 12, initialsFontSize: CGFloat = 8) {
        self.init(icon: profile.icon, provider: profile.provider, name: profile.name,
                  glyphSize: glyphSize, initialsFontSize: initialsFontSize)
    }

    var body: some View {
        if let image = ProfileIconImage.image(for: icon, provider: provider) {
            Image(nsImage: image)
                .renderingMode(.template)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: glyphSize, height: glyphSize)
        } else {
            Text(Self.initials(of: name))
                .font(.system(size: initialsFontSize, weight: .bold, design: .rounded))
        }
    }

    /// Two initials from the first two words, else the first two letters.
    static func initials(of name: String) -> String {
        let words = name.split(separator: " ")
        if words.count >= 2 {
            return String(words[0].prefix(1) + words[1].prefix(1)).uppercased()
        } else if let first = words.first {
            return String(first.prefix(2)).uppercased()
        }
        return "?"
    }
}
