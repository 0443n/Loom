import AppKit
import XCTest
import LoomCore
import LoomCompiler
@testable import LoomUI

final class DocumentLayerTests: XCTestCase {
    func testOriginalPathKeepsLocalPointsAndRoundCaps() throws {
        let source = """
        Path("M7 8L11 8L11 5").contentMode("original").border("#ff0000", width: 2).lineCap("round").frame(width: 20, height: 12)
        """
        let doc = try Document(data: LoomCompiler.compile(source).encoded())
        let host = LoomLayerHost(document: doc, size: CGSize(width: 20, height: 12), trust: .user, scale: 2)
        let pixels = NSBitmapImageRep(cgImage: try XCTUnwrap(LoomLayerSnapshot.image(of: host)))
        XCTAssertGreaterThan(try XCTUnwrap(pixels.colorAt(x: 14, y: 16)).alphaComponent, 0.95)
        XCTAssertEqual(try XCTUnwrap(pixels.colorAt(x: 1, y: 1)).alphaComponent, 0)
        XCTAssertEqual(try XCTUnwrap(pixels.colorAt(x: 20, y: 22)).alphaComponent, 0)
    }

    func testDirectDrawingAndSnapshotFollowTheSameDocument() throws {
        let source = """
        state fill = "#ff0000"
        VStack(spacing: 0) {
            Rect().fill(fill).frame(width: 12, height: 4)
            Rect().fill("#0000ff").frame(width: 12, height: 4)
        }
        """
        let doc = try Document(data: LoomCompiler.compile(source).encoded())
        let host = LoomLayerHost(document: doc, size: CGSize(width: 12, height: 8), trust: .app, scale: 2)
        let layer = LoomDocumentLayer()
        layer.contentsScale = 2
        layer.host = host
        XCTAssertTrue(host.layer.superlayer === layer)
        let image = try XCTUnwrap(LoomLayerSnapshot.image(of: host))
        XCTAssertEqual(image.width, 24)
        let pixels = NSBitmapImageRep(cgImage: image)
        XCTAssertGreaterThan(try XCTUnwrap(pixels.colorAt(x: 4, y: 3)).redComponent, 0.95)
        XCTAssertGreaterThan(try XCTUnwrap(pixels.colorAt(x: 4, y: 12)).blueComponent, 0.95)
        let ctx = try XCTUnwrap(CGContext(data: nil, width: 12, height: 8, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        ctx.translateBy(x: 0, y: 8)
        ctx.scaleBy(x: 1, y: -1)
        host.set("fill", .string("#00ff00"))
        layer.draw(in: ctx)
        let rendered = NSBitmapImageRep(cgImage: try XCTUnwrap(ctx.makeImage()))
        XCTAssertGreaterThan(try XCTUnwrap(rendered.colorAt(x: 4, y: 2)).greenComponent, 0.95)
        layer.host = nil
        XCTAssertNil(host.layer.superlayer)
    }

    func testTextRasterKeepsItsBaselineAndOrientation() throws {
        let source = """
        state smooth = false
        Text(spans: [["text": "33%"]]).font(size: 12, weight: .semibold).color("#000000").smoothFonts(smooth)
            .lineLimit(1).frame(width: 36, height: 16).textAlign(.trailing).offset(y: -1)
        """
        let doc = try Document(data: LoomCompiler.compile(source).encoded())
        let font = NSFont.systemFont(ofSize: 12, weight: .semibold)
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: "33%", attributes: [.font: font, .foregroundColor: NSColor.black]))
        let space = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB))
        for scale: CGFloat in [1, 2] {
            let host = LoomLayerHost(document: doc, initialState: ["smooth": .bool(scale == 1)], size: CGSize(width: 36, height: 16), trust: .app, scale: scale)
            let image = try XCTUnwrap(LoomLayerSnapshot.image(of: host, space: space))
            let ctx = try XCTUnwrap(CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.bytesPerRow, space: space, bitmapInfo: image.bitmapInfo.rawValue))
            ctx.scaleBy(x: scale, y: scale)
            ctx.translateBy(x: 0, y: 16)
            ctx.scaleBy(x: 1, y: -1)
            ctx.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
            ctx.setAllowsFontSubpixelPositioning(true)
            ctx.setShouldSubpixelPositionFonts(true)
            ctx.setAllowsFontSmoothing(scale == 1)
            ctx.setShouldSmoothFonts(scale == 1)
            ctx.textPosition = CGPoint(x: CTLineGetPenOffsetForFlush(line, 1, 36), y: floor(CTFontGetAscent(font) + CTFontGetDescent(font)) - 2)
            CTLineDraw(line, ctx)
            XCTAssertEqual(try XCTUnwrap(image.dataProvider?.data) as Data, try XCTUnwrap(ctx.makeImage()?.dataProvider?.data) as Data)
        }
    }

    func testSourceOutOnlyClearsWithinItsOwnBounds() throws {
        let source = """
        ZStack(alignment: .topLeading) {
            Rect().fill("#ffffff").frame(width: 12, height: 8)
            Rect().fill("#ffffff").frame(width: 6, height: 8).blend("sourceOut")
        }
        """
        let doc = try Document(data: LoomCompiler.compile(source).encoded())
        let host = LoomLayerHost(document: doc, size: CGSize(width: 12, height: 8), trust: .app, scale: 2)
        let pixels = NSBitmapImageRep(cgImage: try XCTUnwrap(LoomLayerSnapshot.image(of: host)))
        XCTAssertEqual(try XCTUnwrap(pixels.colorAt(x: 3, y: 3)).alphaComponent, 0)
        XCTAssertEqual(try XCTUnwrap(pixels.colorAt(x: 19, y: 3)).alphaComponent, 1)
    }
}
