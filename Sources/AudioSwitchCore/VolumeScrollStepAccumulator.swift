import Foundation

package struct VolumeScrollStepAccumulator {
    private let preciseThreshold: Double
    private var accumulatedPreciseDelta = 0.0

    package init(preciseThreshold: Double = 18) {
        self.preciseThreshold = preciseThreshold
    }

    package mutating func consume(
        delta: Double,
        isPrecise: Bool,
        isMomentum: Bool,
        gestureEnded: Bool
    ) -> Int {
        defer {
            if gestureEnded {
                accumulatedPreciseDelta = 0
            }
        }

        guard !isMomentum, delta != 0 else {
            accumulatedPreciseDelta = 0
            return 0
        }

        guard isPrecise else {
            accumulatedPreciseDelta = 0
            return delta > 0 ? 1 : -1
        }

        accumulatedPreciseDelta += delta
        let steps = Int(accumulatedPreciseDelta / preciseThreshold)
        accumulatedPreciseDelta -= Double(steps) * preciseThreshold
        return steps
    }
}
