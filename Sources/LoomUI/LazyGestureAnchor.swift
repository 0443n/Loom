import AppKit
import LoomCore

struct LoomLazyAnchor {
    weak var list: Element?
    let key: Value
    let path: [Int]
    let origin: Element
}

extension LoomView {
    func lazyAnchor(for e: Element) -> LoomLazyAnchor? {
        var path: [Int] = []
        var x = e
        while let p = x.parent {
            if p.isLazy {
                guard let key = runtime.rowKey(of: x), key != .null else { return nil }
                return LoomLazyAnchor(list: p, key: key, path: path.reversed(), origin: e)
            }
            guard let i = p.children.firstIndex(where: { $0 === x }) else { return nil }
            path.append(i)
            x = p
        }
        return nil
    }

    func resolveLazyAnchor(_ anchor: LoomLazyAnchor, current: Element?) -> Element {
        if let current, isAttached(current), lazyRowKey(above: current) == anchor.key { return current }
        if let list = anchor.list, isAttached(list), let i = runtime.lazyIndex(of: anchor.key, in: list), let row = list.lazyRows?[i] {
            var x: Element? = row
            for index in anchor.path {
                guard let parent = x, parent.children.indices.contains(index) else { x = nil; break }
                x = parent.children[index]
            }
            if let x, x.node == anchor.origin.node { return x }
        }
        return anchor.origin
    }

    func isAttached(_ e: Element) -> Bool {
        var x = e
        while let p = x.parent { x = p }
        return x === runtime.root
    }

    func lazyRowKey(above e: Element) -> Value? {
        var x = e
        while let p = x.parent {
            if p.isLazy { return runtime.rowKey(of: x) }
            x = p
        }
        return nil
    }

    func currentDragElement(_ g: inout LoomDragGesture) -> Element? {
        guard let anchor = g.anchor else { return g.element }
        let e = resolveLazyAnchor(anchor, current: g.element)
        g.element = e
        return e
    }

    func currentPressElement() -> Element? {
        guard let anchor = pressAnchor else { return pressElement }
        let e = resolveLazyAnchor(anchor, current: pressElement)
        pressElement = e
        return e
    }
}
