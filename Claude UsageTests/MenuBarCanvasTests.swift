//
//  MenuBarCanvasTests.swift
//  Claude UsageTests
//
//  #374: menu bar images are drawn at the densest attached screen's scale,
//  whatever the main screen's scale is.
//

import XCTest
@testable import Claude_Usage

@MainActor
final class MenuBarCanvasTests: XCTestCase {
    // Kept alive like the other renderer tests: deallocating a MenuBarIconRenderer
    // in a test aborts inside the Swift runtime's MainActor-deinit back-deploy shim.
    private static let renderer = MenuBarIconRenderer()

    func testCanvasIsTwiceThePointSizeAndHoldsTheDrawing() throws {
        let image = NSImage(size: NSSize(width: 30, height: 18))
        image.lockFocusAtMenuBarScale()
        NSColor.red.setFill()
        NSRect(x: 0, y: 0, width: 30, height: 18).fill()
        image.unlockFocusAtMenuBarScale()

        let scale = NSImage.menuBarCanvasScale
        let rep = try XCTUnwrap(image.representations.first as? NSBitmapImageRep)
        XCTAssertEqual(image.representations.count, 1)
        XCTAssertEqual(CGFloat(rep.pixelsWide), (30 * scale).rounded(.up))
        XCTAssertEqual(CGFloat(rep.pixelsHigh), (18 * scale).rounded(.up))
        XCTAssertEqual(rep.size, NSSize(width: 30, height: 18))
        let pixel = try XCTUnwrap(rep.colorAt(x: rep.pixelsWide / 2, y: rep.pixelsHigh / 2)?.usingColorSpace(.deviceRGB))
        XCTAssertEqual(pixel.redComponent, 1, accuracy: 0.01)
        XCTAssertEqual(pixel.alphaComponent, 1, accuracy: 0.01)
    }

    func testGraphicsStateIsRestored() {
        let before = NSGraphicsContext.current
        let image = NSImage(size: NSSize(width: 10, height: 10))
        image.lockFocusAtMenuBarScale()
        image.unlockFocusAtMenuBarScale()
        XCTAssertTrue(NSGraphicsContext.current === before)
    }

    func testScaleIsTheDensestAttachedScreen() {
        let densest = NSScreen.screens.map(\.backingScaleFactor).max() ?? 2
        XCTAssertEqual(NSImage.menuBarCanvasScale, densest)
    }

    func testRendererOutputUsesTheCanvasScale() throws {
        let image = Self.renderer.createDefaultAppLogo(isDarkMode: true)
        let rep = try XCTUnwrap(image.representations.compactMap { $0 as? NSBitmapImageRep }.first)
        XCTAssertEqual(CGFloat(rep.pixelsWide), (image.size.width * NSImage.menuBarCanvasScale).rounded(.up))
    }
}
