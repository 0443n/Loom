import Foundation
import LoomCore
import XCTest

final class MetalGlassModelTests: XCTestCase {
    func testHalfRoundingMatchesBinary16() {
        XCTAssertEqual(MetalGlassHalf.round(1), 1)
        XCTAssertEqual(MetalGlassHalf.round(0.1), 0.0999755859375)
        XCTAssertEqual(MetalGlassHalf.round(-0.3), -0.300048828125)
        XCTAssertEqual(MetalGlassHalf.round(2049), 2048)
        XCTAssertEqual(MetalGlassHalf.round(2051), 2052)
        XCTAssertEqual(MetalGlassHalf.round(65504), 65504)
        XCTAssertEqual(MetalGlassHalf.round(65519), 65504)
        XCTAssertEqual(MetalGlassHalf.round(65520), .infinity)
        XCTAssertEqual(MetalGlassHalf.round(1e-8), 0)
        XCTAssertEqual(MetalGlassHalf.round(3e-8), 5.960464477539063e-08)
        XCTAssertEqual(MetalGlassHalf.round(1.0e-5), 1.0013580322265625e-05)
        XCTAssertEqual(MetalGlassHalf.round(0), 0)
    }

    func testRecipeSaturatesSizeRampsAndKeepsSubduedRules() {
        let light = MetalGlassRecipe().inputs(m: 150)
        XCTAssertEqual(light.num("BleedOpacity"), 0.5 * 86 / 96, accuracy: 1e-12)
        XCTAssertEqual(light.num("BleedAmount"), 52.5, accuracy: 1e-12)
        XCTAssertEqual(light.num("InnerRefractionAmount"), -60)
        XCTAssertEqual(MetalGlassRecipe().inputs(m: 400).num("ShadowRadius"), 24)
        XCTAssertEqual(MetalGlassRecipe().inputs(m: 40).num("BlurOpacity0"), 0)
        let scene = MetalGlassRecipe().scene(elements: [([100, 75, 200, 150], 12)])
        XCTAssertEqual(scene.marginWidth, 52.5, accuracy: 1e-12)
        XCTAssertEqual(scene.backdropScale, 0.5)
        let subdued = MetalGlassRecipe(subdued: true).scene(elements: [([100, 75, 200, 150], 12)])
        XCTAssertEqual(subdued.marginWidth, 16)
        XCTAssertEqual(subdued.rim?.opacity, 0)
        XCTAssertEqual(subdued.backdropScale, 0.25)
        XCTAssertEqual(MetalGlassRecipe(keyWindow: false).scene(elements: [([0, 0, 60, 60], 30)]).marginWidth, 0.5)
    }

    func testPackerFlagsAndHalfFields() {
        let scene = MetalGlassRecipe().scene(elements: [([100, 75, 200, 150], 12)])
        let flags = MetalGlassPacker.flags(scene.inputs)
        XCTAssertEqual(flags.name, "all")
        let u = MetalGlassPacker.pack(scene: scene, capture: MetalGlassPyramidPlan(scene: scene).geometry)
        XCTAssertEqual(u.count, MetalGlassUniforms.count)
        for k in MetalGlassUniforms.face_cm0..<(MetalGlassUniforms.shadow_cm0 + 12) { XCTAssertEqual(u[k], MetalGlassHalf.round(u[k])) }
        XCTAssertEqual(u[MetalGlassUniforms.element_count], 1)
        XCTAssertEqual(u[MetalGlassUniforms.elements], 200)
        XCTAssertEqual(u[MetalGlassUniforms.elements + 1], 150)
        XCTAssertEqual(Double(u[MetalGlassUniforms.clamp_limit]), pow(1.06961, 1 / 2.2), accuracy: 1e-6)
    }

    func testPyramidPlanForTheReferenceGeometry() {
        let scene = MetalGlassRecipe().scene(elements: [([100, 75, 200, 150], 12)])
        let plan = MetalGlassPyramidPlan(scene: scene)
        XCTAssertEqual(plan.c, 1)
        XCTAssertEqual(plan.capOrigin, [46, 21])
        XCTAssertEqual(plan.capSize, [308, 258])
        XCTAssertTrue(plan.noBaseMip)
        XCTAssertEqual(plan.storedSize.map { $0 % 64 }, [0, 0])
        XCTAssertGreaterThan(plan.mips, 1)
        let g = plan.geometry
        XCTAssertEqual(g.texelsPerPoint, 0.5)
        XCTAssertLessThanOrEqual(g.originPoints[0], 46)
    }

    func testSmoothUnionBridgesNearbyShapes() {
        let a = MetalGlassElement(frame: [0, 0, 40, 40], cornerRadius: 20)
        let b = MetalGlassElement(frame: [48, 0, 40, 40], cornerRadius: 20)
        let gap = (x: 44.0, y: 20.0)
        XCTAssertGreaterThan(MetalGlassSDF.distance(gap, elements: [a, b], smoothness: 0), 3.9)
        XCTAssertLessThan(MetalGlassSDF.distance(gap, elements: [a, b], smoothness: 24), 0)
        XCTAssertEqual(MetalGlassSDF.distance((20, 20), elements: [a], smoothness: 8), -20, accuracy: 1e-9)
        let u = MetalGlassSDF.smoothUnion((1, 1, 0), (2, -1, 0), smoothness: 8)
        XCTAssertLessThan(u.d, 1)
    }
}
