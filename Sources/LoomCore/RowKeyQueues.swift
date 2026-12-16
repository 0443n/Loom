/// Rows by key for list reconciliation, each key's rows served first come, first served.
/// An open-addressing table with a seeded multiply mix: integer, double, bool and null keys
/// skip SipHash; strings and other keys mix in their own hash, so equal values always meet.
struct RowKeyQueues<Payload> {
    private var bucketEntry: [Int32]
    private var bucketHead: [Int32]
    private var bucketTail: [Int32]
    private var hashes: [UInt64] = []
    private var keys: [Value] = []
    private(set) var payloads: [Payload] = []
    private var next: [Int32] = []
    private var taken: [Bool] = []
    private var mask: Int

    init(capacity: Int) {
        var size = 8
        while size < capacity * 2 { size <<= 1 }
        bucketEntry = [Int32](repeating: -1, count: size)
        bucketHead = [Int32](repeating: -1, count: size)
        bucketTail = [Int32](repeating: -1, count: size)
        mask = size - 1
        hashes.reserveCapacity(capacity)
        keys.reserveCapacity(capacity)
        payloads.reserveCapacity(capacity)
        next.reserveCapacity(capacity)
        taken.reserveCapacity(capacity)
    }

    var isEmpty: Bool { keys.isEmpty }

    mutating func append(_ key: Value, _ payload: Payload) {
        if (keys.count + 1) * 2 > bucketEntry.count { grow() }
        let e = Int32(keys.count)
        let h = RowKeyQueues.hash(key)
        hashes.append(h)
        keys.append(key)
        payloads.append(payload)
        next.append(-1)
        taken.append(false)
        var i = Int(truncatingIfNeeded: h) & mask
        while true {
            let k = bucketEntry[i]
            if k < 0 {
                bucketEntry[i] = e
                bucketHead[i] = e
                bucketTail[i] = e
                return
            }
            if hashes[Int(k)] == h && keys[Int(k)] == key {
                let tail = bucketTail[i]
                if bucketHead[i] < 0 { bucketHead[i] = e } else { next[Int(tail)] = e }
                bucketTail[i] = e
                return
            }
            i = (i + 1) & mask
        }
    }

    /// The first row not yet taken for `key`, as an index into `payloads`.
    mutating func popFirst(_ key: Value) -> Int? {
        let h = RowKeyQueues.hash(key)
        var i = Int(truncatingIfNeeded: h) & mask
        while true {
            let k = bucketEntry[i]
            if k < 0 { return nil }
            if hashes[Int(k)] == h && keys[Int(k)] == key {
                let e = bucketHead[i]
                guard e >= 0 else { return nil }
                bucketHead[i] = next[Int(e)]
                taken[Int(e)] = true
                return Int(e)
            }
            i = (i + 1) & mask
        }
    }

    /// Rows never taken, in the order they were added.
    func forEachRemaining(_ visit: (Payload) -> Void) {
        for e in taken.indices where !taken[e] { visit(payloads[e]) }
    }

    private mutating func grow() {
        let size = bucketEntry.count * 2
        bucketEntry = [Int32](repeating: -1, count: size)
        bucketHead = [Int32](repeating: -1, count: size)
        bucketTail = [Int32](repeating: -1, count: size)
        mask = size - 1
        for e in keys.indices {
            var i = Int(truncatingIfNeeded: hashes[e]) & mask
            while true {
                let k = bucketEntry[i]
                if k < 0 {
                    bucketEntry[i] = Int32(e)
                    if !taken[e] { bucketHead[i] = Int32(e) }
                    bucketTail[i] = Int32(e)
                    break
                }
                if hashes[Int(k)] == hashes[e] && keys[Int(k)] == keys[e] {
                    if !taken[e] {
                        if bucketHead[i] < 0 { bucketHead[i] = Int32(e) }
                    }
                    bucketTail[i] = Int32(e)
                    break
                }
                i = (i + 1) & mask
            }
        }
    }

    @inline(__always)
    static func hash(_ key: Value) -> UInt64 {
        var x: UInt64
        switch key {
        case .null: x = 0x6a09_e667_f3bc_c908
        case let .bool(b): x = b ? 0xbb67_ae85_84ca_a73b : 0x3c6e_f372_fe94_f82b
        case let .int(i): x = UInt64(UInt(bitPattern: i))
        case let .double(d): x = (d == 0 ? 0 : d.bitPattern) ^ 0xa54f_f53a_5f1d_36f1
        default: x = UInt64(UInt(bitPattern: key.hashValue))
        }
        x ^= RowKeySeed.value
        x ^= x >> 33
        x &*= 0xff51_afd7_ed55_8ccd
        x ^= x >> 33
        x &*= 0xc4ce_b9fe_1a85_ec53
        x ^= x >> 33
        return x
    }
}

enum RowKeySeed {
    static let value = UInt64.random(in: 0 ... .max)
}
