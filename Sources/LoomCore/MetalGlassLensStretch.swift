import Foundation

public struct MetalGlassLensStretchLaw: Sendable {
    public var maxForce = 1086.07
    public var forceScale = 2788.84
    public var followerResponse = 0.0818773
    public var followerDamping = 1.13568
    public var delay = 0.0115131
    public var lag = 0.0177726
    public var response = 0.43501
    public var dampingFraction = 0.574406
    public var anchorInset = 7.5
    public var anchorSideWidth = 15.0
    public var ratioLines: [(h: Double, slope: Double, intercept: Double)] = [(32, 1.40095, -18.962), (38, 1.48600, -23.369), (44, 1.2352, -18.167)]
    public init() {}

    public func ratio(width w: Double, height h: Double) -> Double {
        let L = ratioLines
        guard let first = L.first, let last = L.last else { return 0 }
        func rh(_ l: (h: Double, slope: Double, intercept: Double)) -> Double { l.slope * w + l.intercept }
        var v = h <= first.h ? rh(first) : rh(last)
        if h > first.h && h < last.h, let j = L.firstIndex(where: { $0.h >= h }) {
            let a = L[j - 1], b = L[j], f = (h - a.h) / (b.h - a.h)
            v = rh(a) + (rh(b) - rh(a)) * f
        }
        return max(0, v / max(h, 1))
    }
}

struct MetalGlassLensStretch {
    var law = MetalGlassLensStretchLaw()
    private(set) var active = false
    private var t = 0.0
    private var hist: [(t: Double, u: Double)] = []
    private var e = 0.0
    private var fp = 0.0, fv = 0.0
    private var x = 0.0, xd = 0.0
    private var uStart = 0.0
    private(set) var dir = 1.0
    private var released: MetalGlassSpringValue?
    static let dt = 0.0005

    mutating func start(at t0: Double, centre u: Double) {
        active = true
        t = t0
        hist = [(t0 - 1, u), (t0, u)]
        e = u
        fp = u
        fv = 0
        x = 0
        xd = 0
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
        let a = hist[lo], b = hist[hi]
        return a.u + (b.u - a.u) * (s - a.t) / max(b.t - a.t, 1e-12)
    }

    mutating func step(to t1: Double, centre: (Double) -> Double) {
        guard active, t1 > t else { return }
        if released != nil {
            t = t1
            return
        }
        let L = law
        let w0 = 2 * Double.pi / L.response, z = L.dampingFraction
        let wp = 2 * Double.pi / L.followerResponse, zp = L.followerDamping
        while t < t1 - 1e-12 {
            let h = min(Self.dt, t1 - t)
            t += h
            hist.append((t, centre(t)))
            let a = u(at: t - L.delay)
            if abs(a - uStart) > 0.01 { dir = tanh((a - uStart) / L.anchorSideWidth) }
            e += L.lag > 1e-6 ? h * (a - e) / L.lag : a - e
            let acc = wp * wp * (e - fp) - 2 * zp * wp * fv
            let f = L.maxForce * tanh(acc * (fv >= 0 ? 1 : -1) / L.forceScale)
            fv += h * acc
            fp += h * fv
            xd += h * (f - 2 * z * w0 * xd - w0 * w0 * x)
            x += h * xd
        }
        let keep = t - L.delay - 0.01
        if let i = hist.firstIndex(where: { $0.t >= keep }), i > 1 { hist.removeFirst(i - 1) }
    }

    mutating func release(at ts: Double, spring: MetalGlassSpring, quantum: Double = 0) {
        guard active, released == nil else { return }
        var s = MetalGlassSpringValue(x)
        s.set(x, velocity: xd, at: ts)
        s.retarget(0, spring: spring, at: ts, quantum: quantum)
        released = s
    }

    func deltaW(at ts: Double, steps: ((MetalGlassSpringValue) -> Int?)? = nil) -> Double {
        guard active else { return 0 }
        if let r = released { return r.value(at: ts, steps: steps?(r)) }
        return x
    }
}
