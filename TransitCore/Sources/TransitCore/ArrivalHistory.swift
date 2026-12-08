import Foundation

/// Session history of confirmed arrivals. Forecasts are never promoted by the clock.
public struct ArrivalHistory: Sendable {
    private struct Key: Hashable, Sendable { let runID: String; let sequence: Int }
    private var records: [Key: LiveEstimate] = [:]
    public init() {}
    public mutating func ingest(_ estimate: LiveEstimate?, run: TripOccurrence, time: StopTime) {
        let key = Key(runID: run.id, sequence: time.sequence)
        guard let estimate else { return }
        if [.cancelled, .skipped, .unmatched].contains(estimate.state) { records[key] = nil; return }
        guard let actual = estimate.actualArrival, let observed = estimate.observedAt,
              actual <= observed, estimate.predicted == actual,
              [.onTime, .early, .late].contains(estimate.state) else { return }
        // A delayed/out-of-order response must not overwrite a newer correction.
        if let previous = records[key]?.observedAt, previous > observed { return }
        records[key] = estimate
    }
    public func arrival(run: TripOccurrence, time: StopTime) -> LiveEstimate? {
        records[Key(runID: run.id, sequence: time.sequence)]
    }
    public mutating func retain(runIDs: Set<String>) {
        records = records.filter { runIDs.contains($0.key.runID) }
    }
}

public extension LiveEstimate {
    var actualDelayLabel: String? {
        guard actualArrival != nil, let delay else { return nil }
        guard delay != 0 else { return "In orario" }
        let seconds = abs(delay), minutes = seconds / 60, remainder = seconds % 60
        let duration = minutes == 0 ? "\(remainder) s" : "\(minutes) min" + (remainder == 0 ? "" : " \(remainder) s")
        return delay > 0 ? "+\(duration) di ritardo" : "\(duration) di anticipo"
    }
}
