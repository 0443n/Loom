import AppKit
import LoomCore

final class LoomLazyAppearances {
    struct Tracked {
        weak var list: Element?
        var rows: [Value: [Element]]
    }

    weak var runtime: LoomRuntime?
    let enabled: Bool
    var lists: [ObjectIdentifier: Tracked] = [:]
    var views: [ObjectIdentifier: Element] = [:]
    var nodesWithHandlers: [Int32: Bool] = [:]
    var flushing = false
    var scheduled = false

    init(runtime: LoomRuntime) {
        self.runtime = runtime
        enabled = runtime.document.nodes.contains { node in node.props.contains { $0.key == .onAppear || $0.key == .onDisappear } }
    }

    func listHasHandlers(_ list: Element, nodes: [Node]) -> Bool {
        if let known = nodesWithHandlers[list.node] { return known }
        var visited = Set<Int32>()
        func visit(_ index: Int32) -> Bool {
            guard nodes.indices.contains(Int(index)), visited.insert(index).inserted else { return false }
            let node = nodes[Int(index)]
            if node.props.contains(where: { $0.key == .onAppear || $0.key == .onDisappear }) { return true }
            return node.children.contains(where: visit)
        }
        let found = nodes[Int(list.node)].children.contains(where: visit)
        nodesWithHandlers[list.node] = found
        return found
    }
}

extension LoomView {
    var activeLazyAppearances: LoomLazyAppearances? {
        if let existing = lazyAppearances, existing.runtime === runtime { return existing.enabled ? existing : nil }
        let created = LoomLazyAppearances(runtime: runtime)
        lazyAppearances = created
        return created.enabled ? created : nil
    }

    func scheduleLazyAppearances() {
        guard let tracker = activeLazyAppearances, !tracker.scheduled else { return }
        tracker.scheduled = true
        DispatchQueue.main.async { [weak self, weak tracker] in
            tracker?.scheduled = false
            self?.flushLazyAppearances()
        }
    }

    func flushLazyAppearances() {
        guard let tracker = activeLazyAppearances, !tracker.flushing, !updating else { return }
        tracker.flushing = true
        defer { tracker.flushing = false }
        for _ in 0..<4 {
            guard runLazyAppearances(tracker) else { break }
            update(force: false)
        }
    }

    private func runLazyAppearances(_ tracker: LoomLazyAppearances) -> Bool {
        let nodes = runtime.document.nodes
        var appeared: [(Element, Int32)] = []
        var disappeared: [(Element, Int32)] = []
        var live = Set<ObjectIdentifier>()
        var seen: [ObjectIdentifier: Element] = [:]
        func visit(_ e: Element) {
            if e.isLazy, tracker.listHasHandlers(e, nodes: nodes) {
                track(list: e)
                return
            }
            if e.style.onAppear != nil || e.style.onDisappear != nil {
                let id = ObjectIdentifier(e)
                seen[id] = e
                if tracker.views.removeValue(forKey: id) == nil, let action = e.style.onAppear { appeared.append((e, action)) }
            }
            for child in e.children { visit(child) }
        }
        func track(list: Element) {
            let id = ObjectIdentifier(list)
            live.insert(id)
            var previous = tracker.lists[id]?.rows ?? [:]
            var current: [Value: [Element]] = [:]
            for row in list.children {
                guard let key = runtime.rowKey(of: row) else { continue }
                if let kept = previous.removeValue(forKey: key) {
                    current[key] = kept
                    continue
                }
                var handlers: [Element] = []
                if row.style.onAppear != nil || row.style.onDisappear != nil { handlers.append(row) }
                row.forEachDescendant { e in
                    if e.style.onAppear != nil || e.style.onDisappear != nil { handlers.append(e) }
                }
                current[key] = handlers
                for e in handlers { if let action = e.style.onAppear { appeared.append((e, action)) } }
            }
            for handlers in previous.values {
                for e in handlers { if let action = e.style.onDisappear { disappeared.append((e, action)) } }
            }
            tracker.lists[id] = LoomLazyAppearances.Tracked(list: list, rows: current)
        }
        visit(runtime.root)
        for (id, tracked) in tracker.lists where !live.contains(id) {
            for handlers in tracked.rows.values {
                for e in handlers { if let action = e.style.onDisappear { disappeared.append((e, action)) } }
            }
            tracker.lists[id] = nil
        }
        for e in tracker.views.values { if let action = e.style.onDisappear { disappeared.append((e, action)) } }
        tracker.views = seen
        for (e, action) in disappeared { runtime.perform(action: action, on: e) }
        for (e, action) in appeared { runtime.perform(action: action, on: e) }
        return !appeared.isEmpty || !disappeared.isEmpty
    }
}
