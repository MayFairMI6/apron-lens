// SUBSTANTIVE: a continuous, bounded pointing hold gates candidate confirmation.
import Foundation

public struct PointingHold {
    private static let minimumConfidence = 0.80
    private static let minimumSamples = 3
    private static let minimumDuration: TimeInterval = 0.35
    private static let maximumGap: TimeInterval = 0.20

    private struct Dwell {
        let targetID: String
        let firstTime: TimeInterval
        var lastTime: TimeInterval
        var samples: Int
    }

    private var dwell: Dwell?

    public init() {}

    public var candidateTargetID: String? { dwell?.targetID }

    public mutating func reset() { dwell = nil }

    /// Feed one sample per observation, with time in monotonic seconds.
    /// A returned target is ready for explicit confirmation.
    @discardableResult
    public mutating func observe(targetID: String?, confidence: Double, at time: TimeInterval) -> String? {
        guard let targetID, !targetID.isEmpty,
              (Self.minimumConfidence...1.0).contains(confidence), time.isFinite else {
            reset()
            return nil
        }
        if var current = dwell,
           current.targetID == targetID,
           time > current.lastTime,
           time - current.lastTime <= Self.maximumGap {
            current.lastTime = time
            current.samples = min(current.samples + 1, Self.minimumSamples)
            dwell = current
        } else {
            // A new surface, interrupted stream, or non-increasing clock starts a new hold.
            dwell = Dwell(targetID: targetID, firstTime: time, lastTime: time, samples: 1)
        }
        return readyTarget(at: time)
    }

    public func readyTarget(at time: TimeInterval) -> String? {
        guard let dwell, dwell.samples >= Self.minimumSamples,
              dwell.lastTime - dwell.firstTime >= Self.minimumDuration,
              time >= dwell.lastTime, time - dwell.lastTime <= Self.maximumGap else {
            return nil
        }
        return dwell.targetID
    }
}
