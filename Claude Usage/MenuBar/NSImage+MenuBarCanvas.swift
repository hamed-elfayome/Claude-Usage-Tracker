//
//  NSImage+MenuBarCanvas.swift
//  Claude Usage
//
//  #374: `lockFocus()` rasterizes at the backing scale of the *main* screen at
//  draw time. With a 1x external monitor as the main display, every menu bar
//  image became a 1x bitmap that the built-in Retina screen then upscaled, so
//  percentages and rings looked soft. These draw at the densest attached screen's
//  scale instead: identical to before on a Retina main display or a 1x-only Mac,
//  and sharp on the Retina screen whichever screen is main.
//

import AppKit

extension NSImage {
    /// Pixel density of menu bar canvases: the densest attached screen, so a Retina
    /// screen gets a sharp image even when a 1x monitor is the main display, and a
    /// Mac with only 1x screens keeps the 1x rendering it had before.
    static var menuBarCanvasScale: CGFloat {
        NSScreen.screens.map(\.backingScaleFactor).max() ?? 2
    }

    /// Drop-in replacement for `lockFocus()` that draws at `menuBarCanvasScale`.
    /// Pair with `unlockFocusAtMenuBarScale()`.
    func lockFocusAtMenuBarScale() {
        NSGraphicsContext.saveGraphicsState()
        let scale = Self.menuBarCanvasScale
        guard size.width > 0, size.height > 0,
              let rep = NSBitmapImageRep(
                bitmapDataPlanes: nil,
                pixelsWide: Int((size.width * scale).rounded(.up)),
                pixelsHigh: Int((size.height * scale).rounded(.up)),
                bitsPerSample: 8,
                samplesPerPixel: 4,
                hasAlpha: true,
                isPlanar: false,
                colorSpaceName: .deviceRGB,
                bytesPerRow: 0,
                bitsPerPixel: 0
              ) else {
            return
        }
        // The point size must be set before the context is made: the context takes
        // its point-to-pixel scale from it, and would otherwise draw at 1x into a
        // corner of the bitmap.
        rep.size = size
        guard let context = NSGraphicsContext(bitmapImageRep: rep) else { return }
        addRepresentation(rep)
        NSGraphicsContext.current = context
    }

    func unlockFocusAtMenuBarScale() {
        NSGraphicsContext.current?.flushGraphics()
        NSGraphicsContext.restoreGraphicsState()
    }
}
