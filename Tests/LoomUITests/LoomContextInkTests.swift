import AppKit
import LoomCompiler
import LoomCore
import LoomUI
import XCTest

final class LoomContextInkTests: XCTestCase {
    func testRoundedFillAndClippedStripeMatchAppKitInTheOriginalContext() throws {
        let frame = CGRect(x: 4.25, y: 7.7, width: 57.5, height: 24.25)
        let accent = NSColor(srgbRed: 0.2, green: 0.5, blue: 0.8, alpha: 0.81)
        let document = try LoomCompiler.compile("""
        ZStack(alignment: .topLeading) {
            ZStack(alignment: .topLeading) {
                Rect().frame(width: 3, height: 24.25).background(.testAccent)
            }.frame(width: 57.5, height: 24.25).offset(x: 4.25, y: 7.7)
                .background(color(.testBody, 0.25)).cornerRadius(3).clip()
        }.fillWidth().fillHeight()
        """)
        var theme = LoomTheme.light
        theme.colors["testAccent"] = accent.cgColor
        theme.colors["testBody"] = accent.withAlphaComponent(1).cgColor
        let ink = LoomContextInk(document: document)
        ink.prepare(state: [:], size: CGSize(width: 72, height: 40), theme: theme)

        for scale: CGFloat in [1, 2] {
            let expected = try pixels(scale: scale) { context in
                let path = NSBezierPath(roundedRect: frame, xRadius: 3, yRadius: 3)
                accent.withAlphaComponent(0.25).setFill()
                path.fill()
                path.addClip()
                accent.setFill()
                context.fill(CGRect(x: frame.minX, y: frame.minY, width: 3, height: frame.height))
            }
            let actual = try pixels(scale: scale) { context in
                XCTAssertTrue(ink.draw(in: context, dirtyRect: CGRect(x: 0, y: 0, width: 72, height: 40)))
            }
            XCTAssertEqual(actual, expected, "contextual paint at \(scale)×")
        }
    }

    func testStockContextInkUsesTheOriginalContextAndKeepsItsDisplayListOnNoOpUpdates() throws {
        let frame = CGRect(x: 5.5, y: 23, width: 3.5, height: 2.125)
        let accent = NSColor(srgbRed: 0.2, green: 0.5, blue: 0.8, alpha: 0.9)
        let document = try LoomCompiler.compile("""
        state visible = true
        ZStack(alignment: .topLeading) {
            if visible {
                Rect().frame(width: 3.5, height: 2.125).offset(x: 5.5, y: 23)
                    .background(.testAccent).cornerRadius(2)
            }
        }.fillWidth().fillHeight()
        """)
        var theme = LoomTheme.light
        theme.colors["testAccent"] = accent.cgColor
        let bounds = CGRect(x: 0, y: 0, width: 72, height: 40)
        let view = LoomView(document: document, theme: theme, frame: bounds, trust: .app, usesContextInk: true)
        for scale: CGFloat in [1, 2] {
            let expected = try pixels(scale: scale) { _ in
                accent.setFill()
                NSBezierPath(roundedRect: frame, xRadius: 2, yRadius: 2).fill()
            }
            let actual = try pixels(scale: scale) { _ in view.draw(bounds) }
            XCTAssertEqual(actual, expected)
        }
        XCTAssertTrue(view.layer?.sublayers?.isEmpty ?? true)
        let renders = view.renderPasses
        view.updateNow()
        XCTAssertEqual(view.renderPasses, renders)
        view.runtime.set("visible", .bool(false))
        view.updateNow()
        XCTAssertEqual(view.renderPasses, renders + 1)
        XCTAssertEqual(try pixels(scale: 1) { _ in view.draw(bounds) }, try pixels(scale: 1) { _ in })
    }

    func testAsymmetricInsetStrokeAndCircleMatchAppKitInTheOriginalContext() throws {
        let accent = NSColor(srgbRed: 0.2, green: 0.5, blue: 0.8, alpha: 0.81)
        let document = try LoomCompiler.compile("""
        ZStack(alignment: .topLeading) {
            Rect().frame(width: 57.5, height: 24.25)
                .cornerRadius(topLeading: 0, topTrailing: 8, bottomLeading: 0, bottomTrailing: 0)
                .border(.testAccent, width: 2).offset(x: 4.25, y: 7.7)
            Circle().frame(width: 8, height: 8).background(.testAccent).offset(x: 28.375, y: 3.7)
        }.fillWidth().fillHeight()
        """)
        var theme = LoomTheme.light
        theme.colors["testAccent"] = accent.cgColor
        let ink = LoomContextInk(document: document)
        ink.prepare(state: [:], size: CGSize(width: 72, height: 40), theme: theme)

        for scale: CGFloat in [1, 2] {
            let expected = try pixels(scale: scale) { _ in
                let inset = CGRect(x: 4.25, y: 7.7, width: 57.5, height: 24.25).insetBy(dx: 1, dy: 1)
                let path = NSBezierPath()
                path.move(to: CGPoint(x: inset.minX, y: inset.minY))
                path.line(to: CGPoint(x: inset.maxX - 7, y: inset.minY))
                path.appendArc(from: CGPoint(x: inset.maxX, y: inset.minY),
                               to: CGPoint(x: inset.maxX, y: inset.minY + 7), radius: 7)
                path.line(to: CGPoint(x: inset.maxX, y: inset.maxY))
                path.line(to: CGPoint(x: inset.minX, y: inset.maxY))
                path.close()
                path.lineWidth = 2
                accent.setStroke()
                path.stroke()
                accent.setFill()
                NSBezierPath(ovalIn: CGRect(x: 28.375, y: 3.7, width: 8, height: 8)).fill()
            }
            let actual = try pixels(scale: scale) { context in
                context.setLineCap(.round)
                context.setLineJoin(.round)
                context.setFlatness(1)
                XCTAssertTrue(ink.draw(in: context, dirtyRect: CGRect(x: 0, y: 0, width: 72, height: 40)))
            }
            XCTAssertEqual(actual, expected, "contextual stroke and ellipse at \(scale)×")
        }
    }

    func testVectorAndResolvedFontTextMatchAppKitAtFractionalCoordinates() throws {
        let accent = NSColor(srgbRed: 0.1, green: 0.48, blue: 0.76, alpha: 0.73)
        let font = NSFont.systemFont(ofSize: 17.5, weight: .semibold)
        let document = try LoomCompiler.compile("""
        ZStack(alignment: .topLeading) {
            Path("M0 3.3 L3.15 6.6 L9 0").border(.accentInk, width: 1.5)
                .lineCap("round").lineJoin("round").frame(width: 9, height: 6.6).offset(x: 4.25, y: 7.7)
            Text("◦").font(.resolved).color(.accentInk).offset(x: 19.375, y: 3.7)
        }.fillWidth().fillHeight()
        """)
        var theme = LoomTheme.light
        theme.colors["accentInk"] = accent.cgColor
        let ink = LoomContextInk(document: document)
        ink.prepare(state: [:], size: CGSize(width: 72, height: 40), theme: theme, fonts: ["resolved": font])
        for scale: CGFloat in [1, 2] {
            let expected = try pixels(scale: scale) { context in
                context.setStrokeColor(accent.cgColor)
                context.setLineWidth(1.5)
                context.setLineCap(.round)
                context.setLineJoin(.round)
                context.move(to: CGPoint(x: 4.25, y: 11))
                context.addLine(to: CGPoint(x: 7.4, y: 14.3))
                context.addLine(to: CGPoint(x: 13.25, y: 7.7))
                context.strokePath()
                NSAttributedString(string: "◦", attributes: [.font: font, .foregroundColor: accent])
                    .draw(at: CGPoint(x: 19.375, y: 3.7))
            }
            let actual = try pixels(scale: scale) { context in
                XCTAssertTrue(ink.draw(in: context, dirtyRect: CGRect(x: 0, y: 0, width: 72, height: 40)))
            }
            XCTAssertEqual(actual, expected, "contextual path and text at \(scale)×")
        }
    }

    private func pixels(scale: CGFloat, draw: (CGContext) -> Void) throws -> Data {
        let width = Int(72 * scale)
        let height = Int(40 * scale)
        let space = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB))
        let context = try XCTUnwrap(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                              bytesPerRow: width * 4, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(CGColor(gray: 0.18, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.scaleBy(x: scale, y: scale)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        defer { NSGraphicsContext.restoreGraphicsState() }
        draw(context)
        return try XCTUnwrap(context.makeImage()?.dataProvider?.data) as Data
    }
}
