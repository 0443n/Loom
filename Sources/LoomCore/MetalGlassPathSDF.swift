import Foundation

public enum MetalGlassPathSDF {
    public static let normalSigmaPoints = 1.5
    public static let threshold: Float = 0.5

    public static let marginTable: [(t: Double, margin: Double)] = [
        (0, 8.890357668551713), (1.0 / 6, 8.890357668551713), (31.0 / 96, 13.50482282025848), (0.375, 15.20403615531149),
        (50.0 / 96, 20.28562952656624), (53.39189147949219 / 96, 21.53216791375664), (0.6875, 26.2473000454228),
        (86.0 / 96, 33.9567669781506), (1, 37.90279930729474),
    ]

    public static func margin(m: Double) -> Double {
        let t = min(max((m - 64) / 96, 0), 1)
        for k in 1..<marginTable.count where t <= marginTable[k].t {
            let a = marginTable[k - 1], b = marginTable[k]
            return a.margin + (b.margin - a.margin) * (t - a.t) / (b.t - a.t)
        }
        return marginTable[marginTable.count - 1].margin
    }

    public static func imageRect(box: [Double]) -> [Double] {
        let M = margin(m: min(box[2], box[3]))
        let x0 = (box[0] - M).rounded(.down), y0 = (box[1] - M).rounded(.down)
        let x1 = (box[0] + box[2] + M).rounded(.up), y1 = (box[1] + box[3] + M).rounded(.up)
        return [x0, y0, x1 - x0, y1 - y0]
    }

    public static func groupClamp(m: Double, spacing s: Double) -> Double { max(margin(m: m), s) + 4 }

    public static func groupImageRect(box: [Double], m: Double, spacing s: Double) -> [Double] {
        let g = groupClamp(m: m, spacing: s) - 4
        let x0 = (box[0] - g).rounded(.down), y0 = (box[1] - g).rounded(.down)
        let x1 = (box[0] + box[2] + g).rounded(.up), y1 = (box[1] + box[3] + g).rounded(.up)
        return [x0, y0, x1 - x0, y1 - y0]
    }

    public static func jumps(width: Int, height: Int) -> [Int] {
        var jump = 1
        while jump * 2 < max(width, height) { jump *= 2 }
        var out: [Int] = []
        while jump >= 1 {
            out.append(jump)
            jump /= 2
        }
        return out
    }

    public static func halves(_ v: [Float]) -> [UInt8] {
        v.flatMap { x -> [UInt8] in
            let b = MetalGlassPathSDF.halfBits(x)
            return [UInt8(b & 0xff), UInt8(b >> 8)]
        }
    }

    public static func halfBits(_ x: Float) -> UInt16 {
        let r = MetalGlassHalf.round(x)
        if r == 0 { return r.sign == .minus ? 0x8000 : 0 }
        if r.isInfinite { return r < 0 ? 0xfc00 : 0x7c00 }
        let sign: UInt16 = r < 0 ? 0x8000 : 0
        let a = abs(r)
        if a < 6.103515625e-05 { return sign | UInt16((a / 5.960464477539063e-08).rounded()) }
        let e = UInt16(a.exponent + 15)
        let m = UInt16(((a.significand - 1) * 1024).rounded())
        return sign | (e << 10) | m
    }
}
