import AppKit
import LoomBenchSupport
import LoomCore
@_spi(LoomTools) import LoomUI

struct LoomScreenBudget {
    let kind: String
    var limits: [String: Double]

    init(_ document: Document, file: URL?) throws {
        kind = document.meta["presentation"]?.asString ?? "screen"
        let compact = ["modal", "popover", "sheet"].contains(kind)
        limits = ["memoryMB": compact ? 12 : 32, "cpuMs": compact ? 80 : 200,
                  "firstFrameMs": compact ? 50 : 100, "prepareMs": compact ? 25 : 50, "frameMs": 33.34, "hitches": 1]
        if let url = file?.deletingPathExtension().appendingPathExtension("budget.json"), FileManager.default.fileExists(atPath: url.path) {
            let bytes = try Data(contentsOf: url)
            guard bytes.count <= 4096, let overrides = try? JSONDecoder().decode([String: Double].self, from: bytes) else {
                throw LoomToolError("Expected a numeric budget object in " + url.lastPathComponent)
            }
            for (name, value) in overrides {
                guard limits[name] != nil, value.isFinite, value >= 0, name != "hitches" || value.rounded() == value else {
                    throw LoomToolError("Unknown or invalid screen budget: " + name)
                }
                limits[name] = value
            }
        }
    }

    func report(_ samples: [[String: Double]]) -> [String: Any] {
        var values = [String: Double](), over = [String]()
        for key in limits.keys.sorted() {
            let numbers = samples.compactMap { $0[key] }.sorted()
            guard let limit = limits[key], !numbers.isEmpty else { over.append(key + " unavailable"); continue }
            let value = numbers[numbers.count / 2]
            values[key] = value
            if value > limit { over.append(String(format: "%@ %.3f > %.3f", key, value, limit)) }
        }
        return ["kind": kind, "limits": limits, "measured": values, "samples": samples.count, "regressions": over, "passed": over.isEmpty]
    }
}

extension LoomDeveloperTools {
    public func budget(_ screen: URL, scenario name: String? = nil) throws -> [String: Any] {
        let scenario = try LoomScenarioFile.load(beside: screen).resolve(name)
        let document = try compile(screen)
        return try measureBudget(document, file: screen, scenario: scenario, registry: registry, trust: trust)
    }

    func measureBudget(_ document: Document, file: URL?, scenario: LoomScenario, registry: LoomLibraries, trust: LoomTrust, repetitions: Int = 3, preview: LoomUIContext? = nil) throws -> [String: Any] {
        let policy = try LoomScreenBudget(document, file: file)
        let context = preview ?? context(for: scenario)
        func open() throws -> LoomDeveloperSession {
            try LoomDeveloperSession(document, context: context, registry: registry, scenario: scenario, diagnostics: nil, recordCalls: false, trust: trust)
        }
        try autoreleasepool { _ = try open() }
        var scrolled = false
        let samples = try (0..<repetitions).map { _ in
            try autoreleasepool { () throws -> [String: Double] in
                CATransaction.flush()
                let memory = LoomBenchCounters.footprintKB()
                let cpu = clock()
                let start = CACurrentMediaTime()
                let session = try open()
                CATransaction.flush()
                let first = (CACurrentMediaTime() - start) * 1000
                var peak = LoomBenchCounters.footprintKB()
                try session.playScenario()
                var frames = [Double]()
                func frame(_ action: () throws -> Void) rethrows {
                    let begin = CACurrentMediaTime()
                    try action()
                    CATransaction.flush()
                    frames.append((CACurrentMediaTime() - begin) * 1000)
                    peak = max(peak, LoomBenchCounters.footprintKB())
                }
                let view = session.view
                if let scroll = view.elements(where: { $0.kind == .scroll && $0.maxScrollOffset > 0 && view.automationVisible($0) }, limit: 1).first {
                    scrolled = true
                    for step in 0..<12 {
                        frame { view.scroll(scroll, by: step < 6 ? 37 : -37); view.updateNow() }
                    }
                }
                if scenario.update.isEmpty {
                    var next: LoomDeveloperSession?
                    try frame { next = try open() }
                    withExtendedLifetime(next) {}
                } else { try frame { try session.set(scenario.update) } }
                let cpuTime = Double(clock() - cpu) * 1000 / Double(CLOCKS_PER_SEC)
                var values = ["cpuMs": cpuTime, "firstFrameMs": first, "prepareMs": session.prepareMs,
                              "frameMs": frames.max() ?? 0, "hitches": Double(frames.filter { $0 > 1000 / 60 }.count)]
                if memory > 0, peak > 0 { values["memoryMB"] = max(0, peak - memory) / 1024 }
                return values
            }
        }
        var result = policy.report(samples)
        result["scroll"] = scrolled
        result["switch"] = scenario.update.isEmpty ? "reopen" : "mock update"
        return result
    }
}
