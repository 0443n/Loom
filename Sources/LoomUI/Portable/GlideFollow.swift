import Foundation

public enum LoomGlideFollow {
    public static func keyframes(times pathTimes: [TimeInterval], offsets pathOffsets: [CGFloat], origin: CGFloat = 0, kinks: [CGFloat], base: CGFloat,
                                 position: (CGFloat) -> CGFloat?) -> (times: [TimeInterval], values: [CGFloat]) {
        let count = min(pathTimes.count, pathOffsets.count)
        guard count > 0 else { return ([], []) }
        var times: [TimeInterval] = []
        var values: [CGFloat] = []
        times.reserveCapacity(count + kinks.count * 2)
        values.reserveCapacity(count + kinks.count * 2)
        var last = base
        var crossings: [CGFloat] = []
        crossings.reserveCapacity(kinks.count)
        for index in 0 ..< count {
            let time = pathTimes[index]
            let track = origin + pathOffsets[index]
            if index > 0 {
                let previous = origin + pathOffsets[index - 1]
                let previousTime = pathTimes[index - 1]
                crossings.removeAll(keepingCapacity: true)
                for kink in kinks where (previous - kink) * (track - kink) < 0 {
                    crossings.append((kink - previous) / (track - previous))
                }
                if crossings.count > 1 { crossings.sort() }
                for progress in crossings {
                    last = position(previous + (track - previous) * progress) ?? last
                    times.append(previousTime + (time - previousTime) * Double(progress))
                    values.append(last - base)
                }
            }
            last = position(track) ?? last
            times.append(time)
            values.append(last - base)
        }
        return (times, values)
    }
}
