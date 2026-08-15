import Foundation

private struct LowPass {
    var initialized = false
    var value = 0.0

    mutating func apply(_ next: Double, alpha: Double) -> Double {
        if !initialized {
            initialized = true
            value = next
        } else {
            value = alpha * next + (1 - alpha) * value
        }
        return value
    }
}

struct OneEuro {
    var minCutoff = 1.0
    var beta = 0.012
    var derivativeCutoff = 1.0
    private var signal = LowPass()
    private var derivative = LowPass()
    private var previousRaw: Double?
    private var previousTime: TimeInterval?

    mutating func filter(_ value: Double, at time: TimeInterval) -> Double {
        guard let previousTime, let previousRaw else {
            self.previousTime = time
            self.previousRaw = value
            return signal.apply(value, alpha: 1)
        }
        let dt = max(1.0 / 240.0, min(0.2, time - previousTime))
        let rawDerivative = (value - previousRaw) / dt
        let filteredDerivative = derivative.apply(rawDerivative, alpha: Self.alpha(cutoff: derivativeCutoff, dt: dt))
        let cutoff = minCutoff + beta * abs(filteredDerivative)
        self.previousTime = time
        self.previousRaw = value
        return signal.apply(value, alpha: Self.alpha(cutoff: cutoff, dt: dt))
    }

    mutating func reset() {
        signal = LowPass()
        derivative = LowPass()
        previousRaw = nil
        previousTime = nil
    }

    private static func alpha(cutoff: Double, dt: Double) -> Double {
        let tau = 1.0 / (2.0 * Double.pi * cutoff)
        return 1.0 / (1.0 + tau / dt)
    }
}
