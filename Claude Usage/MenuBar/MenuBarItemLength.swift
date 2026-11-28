//
//  MenuBarItemLength.swift
//  Claude Usage
//
//  Length for a pinned (non-variable) multi-profile status item.
//

import CoreGraphics

enum MenuBarItemLength {
    /// The image width, rounded up to a whole point. AppKit adds its own
    /// standard padding (8pt per side on macOS 15) around a pinned length, so
    /// no margin is added here. Callers must pass a width that does not depend
    /// on usage data, so the length never changes between refreshes.
    static func stable(imageWidth: CGFloat) -> CGFloat {
        ceil(imageWidth)
    }
}
