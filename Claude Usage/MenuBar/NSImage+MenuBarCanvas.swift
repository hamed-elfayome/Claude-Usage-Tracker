//
//  NSImage+MenuBarCanvas.swift
//  Claude Usage
//
//  #374: `lockFocus()` rasterizes at the backing scale of the *main* screen at
//  draw time. With a 1x external monitor as the main display, every menu bar
//  image became a 1x bitmap that the built-in Retina screen then upscaled, so
//  percentages and rings looked soft. These draw into a fixed 2x bitmap instead:
//  identical to before on a Retina main display, sharp on Retina whichever
//  screen is main, and downsampled cleanly on 1x screens.
//

import AppKit

extension NSImage {
    /// Pixel density of menu bar canvases. Every Mac with a Retina display is 2x.
    static let menuBarCanvasScale: CGFloat = 2

    /// Drop-in replacement for `lockFocus()` that always draws at 2x.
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
