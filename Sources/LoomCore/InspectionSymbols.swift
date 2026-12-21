import Foundation

extension LoomDebugSymbols {
    private struct Locations: Codable {
        let sites: [Int32: LoomSourceSite]
        let calls: [LoomSymbol]
        let parents: [Int32: Int32]
    }

    private static let marker = [UInt8](repeating: 255, count: 4)
    private static let maximumBytes = 2 << 20

    public func attaching(to map: Data) -> Data {
        guard nodeSites.count <= 20000, calls.count <= 20000,
              let bytes = try? JSONEncoder().encode(Locations(sites: nodeSites, calls: calls, parents: nodeCalls)),
              bytes.count <= Self.maximumBytes else { return map }
        var result = Data(Self.marker)
        for shift in stride(from: 0, to: 32, by: 8) { result.append(UInt8(truncatingIfNeeded: bytes.count >> shift)) }
        result.append(bytes)
        result.append(map)
        return result
    }

    public static func split(_ data: Data, nodes: Int) -> (symbols: LoomDebugSymbols?, map: Data)? {
        guard data.starts(with: marker) else { return (nil, data) }
        guard data.count >= 8 else { return nil }
        let length = data.dropFirst(4).prefix(4).reversed().reduce(0) { ($0 << 8) | Int($1) }
        guard length <= maximumBytes, length <= data.count - 8,
              let locations = try? JSONDecoder().decode(Locations.self, from: data.dropFirst(8).prefix(length)),
              locations.calls.count <= 20000, locations.sites.count <= min(20000, nodes),
              locations.sites.keys.allSatisfy({ $0 >= 0 && Int($0) < nodes }),
              locations.parents.allSatisfy({ $0.key >= 0 && Int($0.key) < nodes && locations.calls.indices.contains(Int($0.value)) }),
              locations.calls.enumerated().allSatisfy({ $0.element.parent >= -1 && Int($0.element.parent) < $0.offset }) else { return nil }
        let symbols = LoomDebugSymbols()
        symbols.nodeSites = locations.sites
        symbols.calls = locations.calls
        symbols.nodeCalls = locations.parents
        return (symbols, data.dropFirst(8 + length))
    }
}
