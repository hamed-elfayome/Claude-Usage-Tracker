//
//  ProfileIconImage.swift
//  Claude Usage
//
//  Single source of the image behind a `ProfileIcon`, shared by the menu bar
//  renderer and the SwiftUI badges so both always show the same glyph.
//

import AppKit

enum ProfileIconImage {
    /// The image for `icon`, or `nil` for `.initial` (callers draw the letter).
    /// A symbol that fails to load falls back to the provider logo, which in
    /// turn falls back to the descriptor's SF Symbol when no asset exists.
    static func image(for icon: ProfileIcon, provider: Provider) -> NSImage? {
        switch icon {
        case .initial:
            return nil
        case .symbol(let symbol):
            if let image = NSImage(systemSymbolName: symbol.systemName, accessibilityDescription: symbol.label) {
                return image
            }
            return providerLogo(for: provider)
        case .providerLogo:
            return providerLogo(for: provider)
        }
    }

    static func providerLogo(for provider: Provider) -> NSImage? {
        let descriptor = ProviderRegistry.descriptor(for: provider)
        if let asset = NSImage(named: descriptor.logoAssetName) {
            return asset
        }
        return NSImage(systemSymbolName: descriptor.logoSystemSymbolFallback,
                       accessibilityDescription: descriptor.displayName)
    }

    /// Upper-cased first letter of `name`, the `.initial` glyph.
    static func initial(of name: String) -> String {
        String(name.trimmingCharacters(in: .whitespaces).prefix(1)).uppercased()
    }
}

/// What the renderer needs to draw a profile's glyph.
struct ProfileGlyph {
    let icon: ProfileIcon
    let provider: Provider
    let name: String

    init(icon: ProfileIcon, provider: Provider, name: String) {
        self.icon = icon
        self.provider = provider
        self.name = name
    }

    init(profile: Profile) {
        self.init(icon: profile.icon, provider: profile.provider, name: profile.name)
    }
}

extension MenuBarIconRenderer {
    /// Draws a profile's glyph centred in `rect`, tinted `color`, into the
    /// current graphics context. `.initial` draws the letter in `letterFont`.
    func drawProfileGlyph(
        _ glyph: ProfileGlyph,
        in rect: NSRect,
        color: NSColor,
        letterFont: NSFont = .systemFont(ofSize: 8, weight: .bold)
    ) {
        guard let source = ProfileIconImage.image(for: glyph.icon, provider: glyph.provider) else {
            let letter = ProfileIconImage.initial(of: glyph.name) as NSString
            let attributes: [NSAttributedString.Key: Any] = [.font: letterFont, .foregroundColor: color]
            let size = letter.size(withAttributes: attributes)
            letter.draw(at: NSPoint(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2),
                        withAttributes: attributes)
            return
        }

        // Fit the glyph's aspect ratio inside rect.
        let sourceSize = source.size
        guard sourceSize.width > 0, sourceSize.height > 0 else { return }
        let scale = min(rect.width / sourceSize.width, rect.height / sourceSize.height)
        let drawSize = NSSize(width: sourceSize.width * scale, height: sourceSize.height * scale)
        let drawRect = NSRect(x: rect.midX - drawSize.width / 2, y: rect.midY - drawSize.height / 2,
                              width: drawSize.width, height: drawSize.height)

        // Tint: draw the template image into its own canvas, then fill the
        // colour over its alpha so only the glyph's shape is painted.
        let tinted = NSImage(size: drawSize)
        tinted.lockFocusAtMenuBarScale()
        source.draw(in: NSRect(origin: .zero, size: drawSize), from: .zero, operation: .sourceOver, fraction: 1.0)
        color.set()
        NSRect(origin: .zero, size: drawSize).fill(using: .sourceAtop)
        tinted.unlockFocusAtMenuBarScale()

        tinted.draw(in: drawRect, from: .zero, operation: .sourceOver, fraction: 1.0)
    }
}
