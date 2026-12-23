#if DEBUG && os(macOS)
import AppKit
import XCTest
@testable import LoomUI

final class GPUIMirrorParticlesTests: XCTestCase {
    private func speckle() throws -> CGImage {
        let context = try XCTUnwrap(CGContext(data: nil, width: 4, height: 4, bitsPerComponent: 8, bytesPerRow: 0,
                                              space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 4, height: 4))
        return try XCTUnwrap(context.makeImage())
    }

    private func assertMoved(_ rects: [CGRect], _ first: [CGRect], by dy: CGFloat, line: UInt = #line) {
        XCTAssertEqual(rects.count, first.count, line: line)
        for (rect, old) in zip(rects, first) {
            XCTAssertEqual(rect.minX, old.minX, accuracy: 0.001, line: line)
            XCTAssertEqual(rect.minY, old.minY + dy, accuracy: 0.001, line: line)
            XCTAssertEqual(rect.size, old.size, line: line)
        }
    }

    func testEmitterParticlesAreDrawnInTheSceneAndMoveWithTheirRow() throws {
        let root = CALayer()
        root.isGeometryFlipped = true
        root.frame = CGRect(x: 0, y: 0, width: 200, height: 200)
        let content = CALayer()
        content.delegate = LoomActionlessDelegate.shared
        content.frame = root.bounds
        root.addSublayer(content)
        let row = CALayer()
        row.delegate = LoomActionlessDelegate.shared
        row.frame = CGRect(x: 0, y: 20, width: 200, height: 60)
        content.addSublayer(row)
        let emitter = LoomEmitterLayer()
        emitter.frame = CGRect(x: 10, y: 10, width: 80, height: 40)
        emitter.emitterPosition = CGPoint(x: 40, y: 20)
        emitter.emitterSize = CGSize(width: 80, height: 40)
        emitter.emitterShape = .rectangle
        let cell = CAEmitterCell()
        cell.contents = try speckle()
        cell.birthRate = 20
        cell.lifetime = 1.5
        cell.velocity = 10
        cell.emissionRange = .pi * 2
        cell.color = CGColor(srgbRed: 1, green: 0.75, blue: 0.15, alpha: 1)
        emitter.emitterCells = [cell]
        row.addSublayer(emitter)
        let mirror = GPUIMirror()
        let sink = GPUIRecordingSink()
        func record(_ time: Double) -> [CGRect] {
            CATransaction.flush()
            return mirror.frame(root: root, size: root.bounds.size, scale: 2, time: time, sink: sink).natives
        }

        XCTAssertEqual(record(1), [])
        XCTAssertEqual(record(2), [])
        let first = sink.images.map(\.rect)
        XCTAssertGreaterThan(first.count, 10)
        XCTAssertLessThanOrEqual(first.count, 31)
        let area = CGRect(x: 10, y: 30, width: 80, height: 40).insetBy(dx: -20, dy: -20)
        XCTAssertTrue(first.allSatisfy { area.contains($0) })

        content.bounds.origin.y = 15
        XCTAssertEqual(record(2), [])
        assertMoved(sink.images.map(\.rect), first, by: -15)

        row.position.y += 7
        XCTAssertEqual(record(2), [])
        assertMoved(sink.images.map(\.rect), first, by: -8)

        cell.birthRate = 0
        emitter.emitterCells = [cell]
        XCTAssertEqual(record(2.5), [])
        XCTAssertFalse(sink.images.isEmpty)
        XCTAssertEqual(record(5), [])
        XCTAssertTrue(sink.images.isEmpty)
    }

    func testParticleRunsAreDeterministic() {
        let emitter = CAEmitterLayer()
        let cell = CAEmitterCell()
        cell.birthRate = 10
        cell.lifetime = 1
        cell.velocity = 30
        emitter.emitterCells = [cell]
        let source = GPUIParticleSource(emitter)
        let a = source.particles(from: 0, until: nil, at: 3)
        XCTAssertEqual(a, source.particles(from: 0, until: nil, at: 3))
        XCTAssertEqual(a.count, 10)
        XCTAssertTrue(source.particles(from: 0, until: 1, at: 3).isEmpty)
    }
}
#endif
