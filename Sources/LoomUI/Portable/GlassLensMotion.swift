import Foundation
import LoomCore

enum GlassLensMotion {
    static func startTime(receipt: Double, replaying: Bool, grid: MetalGlassSegmentedLens.FrameGrid?, timerTime: @autoclosure () -> Double?) -> Double? {
        if replaying { return receipt }
        guard let grid else { return timerTime() }
        let target = grid.target(after: receipt, frames: 0)
        return grid.delivered(target) ? target : nil
    }

    static func spring(centerDelta: Double, from: Double, to: Double) -> MetalGlassSpring {
        if abs(centerDelta) > 1 { return .move }
        if to > from { return .lift }
        if to < from { return .drop }
        return .move
    }

    struct Springs {
        let position: MetalGlassSpring
        let size: MetalGlassSpring
        let optics: MetalGlassSpring
    }

    static let tabHold = 0.22

    static func tab(from: Double, to: Double) -> Springs {
        let lift = MetalGlassSpring(response: 0.25, dampingFraction: 1)
        return Springs(position: from > 0 && to > 0 ? MetalGlassSpring(response: 0.29, dampingFraction: 0.77) : MetalGlassSpring(response: 0.4, dampingFraction: 0.85),
                       size: lift, optics: to < from ? MetalGlassSpring(response: 0.4, dampingFraction: 1) : lift)
    }
}

struct GlassLensFlex {
    private struct Axis {
        let gain: Double
        let memory: Double
        let stiffness: Double
        let damping: Double
        let range: ClosedRange<Double>
        var average = 0.0
        var offset = 0.0
        var velocity = 0.0

        init(gain: Double, memory: Double, response: Double, dampingFraction: Double, range: ClosedRange<Double>) {
            let omega = 2 * Double.pi / response
            self.gain = gain
            self.memory = memory
            self.range = range
            stiffness = omega * omega
            damping = 2 * dampingFraction * omega
        }

        var scale: Double { min(range.upperBound, max(range.lowerBound, 1 + offset)) }
        var isSettled: Bool { abs(offset) < 0.0005 && abs(velocity) < 0.005 && average * abs(gain) < 0.0005 }

        mutating func step(speed: Double, by dt: Double) {
            average += (speed - average) * (1 - exp(-dt / memory))
            velocity += (stiffness * (gain * (speed - average) - offset) - damping * velocity) * dt
            offset += velocity * dt
        }
    }

    private static let resetGap = 0.1
    private static let stepLength = 1.0 / 480

    private var x = Axis(gain: 3.1e-4, memory: 0.15, response: 0.63, dampingFraction: 0.53, range: 0.83...1.18)
    private var y = Axis(gain: -3.8e-4, memory: 0.2, response: 0.61, dampingFraction: 0.54, range: 0.73...1.18)
    private var last: (time: Double, center: Double)?

    var isSettled: Bool { x.isSettled && y.isSettled }

    mutating func reset() { self = GlassLensFlex() }

    mutating func advance(to time: Double, center: Double, lifted: Bool) {
        guard let last, time - last.time < Self.resetGap else {
            reset()
            self.last = (time, center)
            return
        }
        let elapsed = time - last.time
        guard elapsed > 0 else { return }
        let speed = lifted ? abs(center - last.center) / elapsed : 0, steps = max(1, Int((elapsed / Self.stepLength).rounded(.up)))
        for _ in 0..<steps {
            x.step(speed: speed, by: elapsed / Double(steps))
            y.step(speed: speed, by: elapsed / Double(steps))
        }
        self.last = (time, center)
    }

    func apply(to frame: CGRect) -> CGRect {
        let width = Double(frame.width) * x.scale, height = Double(frame.height) * y.scale
        return CGRect(x: Double(frame.midX) - width / 2, y: Double(frame.midY) - height / 2, width: width, height: height)
    }
}

struct LoomGlassLensSprings {
    private var x = MetalGlassSpringValue(0)
    private var y = MetalGlassSpringValue(0)
    private var width = MetalGlassSpringValue(0)
    private var height = MetalGlassSpringValue(0)
    private var progress = MetalGlassSpringValue(0)
    private var optics = MetalGlassSpringValue(0)
    private var lifted = -Double.infinity
    var followsTabs = false
    private var queued: [(receipt: Double, frame: CGRect, progress: Double)] = []
    private(set) var isPlaced = false

    mutating func place(_ frame: CGRect, progress: Double) {
        x = MetalGlassSpringValue(anchor(frame).x)
        y = MetalGlassSpringValue(anchor(frame).y)
        width = MetalGlassSpringValue(Double(frame.width))
        height = MetalGlassSpringValue(Double(frame.height))
        self.progress = MetalGlassSpringValue(progress)
        optics = MetalGlassSpringValue(progress)
        queued = []
        isPlaced = true
    }

    mutating func move(to frame: CGRect, progress: Double, receipt: Double) {
        let last = queued.last?.progress ?? self.progress.target
        if progress > last { lifted = receipt }
        queued.append((followsTabs && progress < last ? max(receipt, lifted + GlassLensMotion.tabHold) : receipt, frame, progress))
    }

    mutating func startQueued(replaying: Bool, grid: @autoclosure () -> MetalGlassSegmentedLens.FrameGrid?, timerTime: @autoclosure () -> Double?) {
        while let next = queued.first,
              let start = GlassLensMotion.startTime(receipt: next.receipt, replaying: replaying, grid: grid(), timerTime: timerTime()) {
            queued.removeFirst()
            retarget(next.frame, progress: next.progress, at: start)
        }
    }

    private mutating func retarget(_ frame: CGRect, progress goal: Double, at time: Double) {
        let quantum = MetalGlassPress.clockStep
        let springs: GlassLensMotion.Springs
        if followsTabs {
            springs = GlassLensMotion.tab(from: progress.target, to: goal)
        } else {
            let center = x.value(at: time) + width.value(at: time) / 2
            let one = GlassLensMotion.spring(centerDelta: center - (Double(frame.minX) + Double(frame.width) / 2), from: progress.target, to: goal)
            springs = GlassLensMotion.Springs(position: one, size: one, optics: one)
        }
        x.retarget(anchor(frame).x, spring: springs.position, at: time, quantum: quantum)
        y.retarget(anchor(frame).y, spring: springs.position, at: time, quantum: quantum)
        width.retarget(Double(frame.width), spring: springs.size, at: time, quantum: quantum)
        height.retarget(Double(frame.height), spring: springs.size, at: time, quantum: quantum)
        progress.retarget(goal, spring: springs.size, at: time, quantum: quantum)
        optics.retarget(goal, spring: springs.optics, at: time, quantum: quantum)
    }

    func frame(at time: Double, grid: MetalGlassSegmentedLens.FrameGrid?) -> CGRect {
        let w = max(0, value(width, at: time, grid: grid)), h = max(0, value(height, at: time, grid: grid))
        let part: Double = followsTabs ? 0.5 : 0
        return CGRect(x: value(x, at: time, grid: grid) - w * part, y: value(y, at: time, grid: grid) - h * part, width: w, height: h)
    }

    private func anchor(_ frame: CGRect) -> (x: Double, y: Double) {
        followsTabs ? (Double(frame.midX), Double(frame.midY)) : (Double(frame.minX), Double(frame.minY))
    }

    func progress(at time: Double, grid: MetalGlassSegmentedLens.FrameGrid?) -> Double {
        min(1, max(0, value(progress, at: time, grid: grid)))
    }

    func optics(at time: Double, grid: MetalGlassSegmentedLens.FrameGrid?) -> Double {
        min(1, max(0, value(optics, at: time, grid: grid)))
    }

    private func value(_ spring: MetalGlassSpringValue, at time: Double, grid: MetalGlassSegmentedLens.FrameGrid?) -> Double {
        spring.value(at: time, steps: spring.quantum > 0 ? grid?.linkSteps(from: spring.startTime, to: time, rate: 300) : nil)
    }

    func isSettled(at time: Double) -> Bool {
        queued.isEmpty && [x, y, width, height, progress, optics].allSatisfy { $0.isSettled(at: time) }
    }

    mutating func remove() {
        queued = []
        isPlaced = false
    }
}
