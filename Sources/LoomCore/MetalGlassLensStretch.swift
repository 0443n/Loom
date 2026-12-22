import Foundation

public struct MetalGlassLensStretchLaw: Sendable {
    public var gain = 0.30924
    public var response = 0.44784
    public var dampingFraction = 0.51662
    public var window = 0.03281
    public var delay = 0.0219
    public var speedSaturation = 274.15
    public var tau = 0.02088
    public var anchorInset = 7.5
    public var anchorSideWidth = 15.0
    public var ratioSlope = 1.2352, ratioIntercept = -18.167
    public init() {}

    public func ratio(width w: Double, height h: Double) -> Double { max(0, (ratioSlope * w + ratioIntercept) / max(h, 1)) }
}

struct MetalGlassLensStretch {
    var law = MetalGlassLensStretchLaw()
    private(set) var active = false
    private var t = 0.0
    private var hist: [(t: Double, u: Double)] = []
    private var e = 0.0, q = 0.0, qd = 0.0
    private var uStart = 0.0
    private(set) var dir = 1.0
    private var released: MetalGlassSpringValue?
    static let dt = 0.0005

    mutating func start(at t0: Double, centre u: Double) {
        active = true
        t = t0
        hist = [(t0 - 1, u), (t0, u)]
        e = 0
        q = 0
        qd = 0
        released = nil
        uStart = u
        dir = 1
    }

    mutating func stop() {
        active = false
        released = nil
    }

    private func u(at s: Double) -> Double {
        var lo = 0, hi = hist.count - 1
        if s >= hist[hi].t { return hist[hi].u }
        if s <= hist[0].t { return hist[0].u }
        while hi - lo > 1 {
            let m = (lo + hi) / 2
            if hist[m].t <= s { lo = m } else { hi = m }
        }
        return hist[lo].u
    }

    mutating func step(to t1: Double, centre: (Double) -> Double) {
        guard active, t1 > t else { return }
        if released != nil {
            t = t1
            return
        }
        let L = law, w0 = 2 * Double.pi / L.response, z = L.dampingFraction
        while t < t1 - 1e-12 {
            let h = min(Self.dt, t1 - t)
            t += h
            hist.append((t, centre(t)))
            let a = u(at: t - L.delay), b = u(at: t - L.delay - L.window)
            if abs(a - uStart) > 0.01 { dir = tanh((a - uStart) / L.anchorSideWidth) }
            let v = (a - b) / L.window
            let d = L.speedSaturation * tanh(abs(v) / L.speedSaturation)
            e += h * (d - e) / L.tau
            qd += h * (e - 2 * z * w0 * qd - w0 * w0 * q)
            q += h * qd
        }
        let keep = t - L.delay - L.window - 0.01
        if let i = hist.firstIndex(where: { $0.t >= keep }), i > 1 { hist.removeFirst(i - 1) }
    }

    mutating func release(at ts: Double, spring: MetalGlassSpring, quantum: Double = 0) {
        guard active, released == nil else { return }
        var s = MetalGlassSpringValue(law.gain * qd)
        let w0 = 2 * Double.pi / law.response
        let rate = law.gain * (e - 2 * law.dampingFraction * w0 * qd - w0 * w0 * q)
        s.set(law.gain * qd, velocity: rate, at: ts)
        s.retarget(0, spring: spring, at: ts, quantum: quantum)
        released = s
    }

    func deltaW(at ts: Double) -> Double {
        guard active else { return 0 }
        if let r = released { return r.value(at: ts) }
        return law.gain * qd
    }
}
