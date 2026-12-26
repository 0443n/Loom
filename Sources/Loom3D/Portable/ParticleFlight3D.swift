import Foundation
import LoomSIMD

struct ParticleCard3D {
    var centre: F3
    var across: F3
    var along: F3
    var color: F3
    var code: UInt8
    var isNarrow: Bool
}

struct ParticleFlight3D {
    static let narrowShare: Float = 0.35
    private static let hopSeconds: Float = 0.35
    private static let bisections = 10

    let system: ParticlesGPU
    let heights: ParticleHeights3D?
    let clock: Float
    let wraps: Float
    let eye: F3
    let right: F3
    let up: F3

    init(_ system: ParticlesGPU, heights: ParticleHeights3D?, time: Double, eye: F3, right: F3, up: F3) {
        self.system = system
        self.heights = system.grid.w > 0.5 ? heights : nil
        clock = Float(time.truncatingRemainder(dividingBy: ScenePhases3D.clockWrap))
        wraps = Float((time / ScenePhases3D.clockWrap).rounded(.down))
        (self.eye, self.right, self.up) = (eye, right, up)
    }

    var count: Int { Int(system.counts.y) }
    var splashes: Int { Int(system.counts.z & 255) }

    struct Particle {
        var hash: UInt32
        var life: Float
        var age: Float
        var start: F3
        var velocity: F3
        var phase: Float
        var landing: Float?
    }

    private static func fract(_ x: Float) -> Float { min(x - x.rounded(.down), 0x1.fffffep-1) }

    private static func mix(_ a: Float, _ b: Float, _ t: Float) -> Float { a + (b - a) * t }

    private static func first(_ v: F4) -> F3 { F3(v.x, v.y, v.z) }

    static func hash(_ x: Int, _ y: UInt32) -> UInt32 {
        var h = UInt32(truncatingIfNeeded: x) &* 0x8DA6_B343 &+ y &* 0xD816_3841
        h ^= h >> 15
        h = h &* 0x2C1B_3C6D
        h ^= h >> 12
        h = h &* 0x297A_2D39
        h ^= h >> 15
        return h
    }

    static func random(_ hash: UInt32, _ salt: UInt32) -> Float {
        var x = hash ^ (salt &* 0x9E37_79B9)
        x ^= x >> 16
        x = x &* 0x7FEB_352D
        x ^= x >> 15
        x = x &* 0x846C_A68B
        x ^= x >> 16
        return Float(x & 0xFF_FFFF) / 16_777_216
    }

    private static func code(_ codes: SIMD4<UInt32>, _ count: UInt32, _ share: Float) -> UInt8 {
        let n = min(max(count, 1), 16), k = min(UInt32(share * Float(n)), n - 1)
        return UInt8(truncatingIfNeeded: codes[Int(k >> 2)] >> ((k & 3) * 8))
    }

    private func ground(_ p: F3) -> Float { heights?.height(p.x, p.z) ?? 0 }

    private func wrapped(_ p: F3) -> F3 {
        let span = system.boxSize.w
        guard span > 0 else { return p }
        return F3(system.box.x + (Self.fract((p.x - system.box.x) / span + 0.5) - 0.5) * span, p.y,
                  system.box.z + (Self.fract((p.z - system.box.z) / span + 0.5) - 0.5) * span)
    }

    func position(_ p: Particle, at age: Float) -> F3 {
        let drag = system.velocityLow.w, a = Self.first(system.accel), wander = system.accel.w
        var place = p.start
        if drag > 1e-3 {
            let settled = a / drag, reach: Float = (1 - exp(-drag * age)) / drag
            place += settled * age
            place += (p.velocity - settled) * reach
        } else {
            place += p.velocity * age
            place += a * (0.5 * age * age)
        }
        if wander > 0 {
            let x: Float = sin(age * 1.7 + p.phase), y: Float = sin(age * 1.3 + p.phase * 1.9) * 0.6, z: Float = sin(age * 1.1 + p.phase * 2.7)
            place += F3(x, y, z) * wander
        }
        return wrapped(place)
    }

    func velocity(_ p: Particle, at age: Float) -> F3 {
        let drag = system.velocityLow.w, a = Self.first(system.accel)
        guard drag > 1e-3 else { return p.velocity + a * age }
        let settled = a / drag
        return settled + (p.velocity - settled) * exp(-drag * age)
    }

    func particle(_ index: Int) -> Particle {
        let s = system, h = Self.hash(index, s.counts.w)
        func r(_ k: UInt32) -> Float { Self.random(h, k + 1) }
        let life = Self.mix(s.life.x, s.life.y, r(0)), cycle = max(life, Self.mix(s.life.z, s.life.w, r(1)))
        let turns: Float = wraps * Self.fract(Float(ScenePhases3D.clockWrap) / cycle) + clock / cycle + r(2)
        let age = Self.fract(turns) * cycle, share = F3(r(3), r(4), r(5)) - F3(repeating: 0.5)
        var start = Self.first(s.box) + share * Self.first(s.boxSize)
        if s.boxSize.w > 0 { (start.x, start.z) = (r(3) * s.boxSize.w, r(5) * s.boxSize.w) }
        let low = Self.first(s.velocityLow), high = Self.first(s.velocityHigh)
        let velocity = low + (high - low) * F3(r(6), r(7), r(8)) + Self.first(s.wind)
        return Particle(hash: h, life: life, age: age, start: start, velocity: velocity, phase: r(9) * 6.2831, landing: nil)
    }

    func landing(_ p: Particle) -> Float? {
        guard heights != nil else { return nil }
        let end = position(p, at: p.life)
        guard end.y < ground(end) else { return nil }
        var low: Float = 0, high = p.life
        for _ in 0..<Self.bisections {
            let middle = (low + high) * 0.5, q = position(p, at: middle)
            if q.y < ground(q) { high = middle } else { low = middle }
        }
        return high
    }

    func forEachCard(_ index: Int, _ body: (ParticleCard3D) -> Void) {
        var p = particle(index)
        guard p.age <= p.life || splashes > 0 else { return }
        p.landing = landing(p)
        if let card = flying(p) { body(card) }
        guard splashes > 0, let landing = p.landing else { return }
        let since = p.age - landing
        guard since >= 0, since <= system.spin.w else { return }
        for piece in 0..<splashes { body(splash(p, piece, landing: landing, since: since)) }
    }

    private func flying(_ p: Particle) -> ParticleCard3D? {
        let s = system
        guard p.age <= p.life else { return nil }
        var shown = p.age, hop: Float = 0, streaks = s.size.z > 0
        if let landing = p.landing, p.age > landing {
            let since = p.age - landing
            guard s.colorEnd.w > 0, since <= Self.hopSeconds else { return nil }
            shown = landing
            hop = s.colorEnd.w * 0.5 * sin(3.14159 * since / Self.hopSeconds)
            streaks = false
        }
        var place = position(p, at: shown)
        place.y += hop
        let t = min(1, max(0, p.age / p.life)), start = Self.first(s.colorStart), end = Self.first(s.colorEnd)
        return card(place, size: Self.mix(s.size.x, s.size.y, t), color: start + (end - start) * t,
                    code: Self.code(s.codes, s.counts.x, Self.random(p.hash, 10)),
                    velocity: streaks ? velocity(p, at: shown) : .zero,
                    spin: Self.mix(s.spin.x, s.spin.y, Self.random(p.hash, 7)) * p.age)
    }

    private func splash(_ p: Particle, _ piece: Int, landing: Float, since: Float) -> ParticleCard3D {
        let s = system, q = position(p, at: landing)
        let angle = (Float(piece) + Self.random(p.hash, 5)) * 2.094, spread = since / s.spin.w
        let reach: Float = splashes > 1 ? spread * 0.12 : 0
        let place = F3(q.x + cos(angle) * reach, ground(q) + 0.02 + spread * 0.04, q.z + sin(angle) * reach)
        return card(place, size: s.spin.z * (0.6 + 0.6 * spread), color: Self.first(s.colorStart) * (1 - spread * 0.6),
                    code: Self.code(s.splashCodes, s.counts.z >> 8, Self.random(p.hash, 20 + UInt32(piece))), velocity: .zero, spin: 0)
    }

    private func card(_ place: F3, size: Float, color: F3, code: UInt8, velocity: F3, spin: Float) -> ParticleCard3D {
        let toCamera = eye - place, distance = simd_length(toCamera), speed = simd_length(velocity)
        let far = min(1, max(0, (distance - 3) / 25)) * system.size.w
        var right = right, up = up, length = size
        if speed > 1e-3 {
            let axis = velocity / speed, side = simd_cross(axis, toCamera / max(distance, 1e-4))
            if simd_length(side) > 1e-3 {
                right = simd_normalize(side)
                up = axis
                length = size + speed * system.size.z * (1 - 0.6 * far)
            }
        } else if spin != 0 {
            let c = cos(spin), k = sin(spin)
            (right, up) = (right * c + up * k, up * c - right * k)
        }
        return ParticleCard3D(centre: place, across: right * size, along: up * length, color: color * (1 - 0.65 * far), code: code, isNarrow: length > size * 2.5)
    }
}
