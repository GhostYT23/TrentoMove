import Foundation

public struct BoardArrival: Identifiable, Sendable {
    public let departure: StopDeparture
    public let estimate: LiveEstimate?
    public var id: String { departure.id }
    public var scheduled: Date { departure.occurrence.displayTime(departure.time) }
    public var expected: Date { estimate?.predicted ?? scheduled }
}

public enum ArrivalBoard {
    /// Candidates include earlier scheduled buses: a late bus must not disappear
    /// merely because its theoretical arrival has passed. Forecasts only affect
    /// the live board; historical/future browsing keeps the selected timetable.
    public static func select(_ candidates: [StopDeparture], at date: Date, live: Bool,
                              estimate: (TripOccurrence, StopTime) -> LiveEstimate?) -> [BoardArrival] {
        var result: [BoardArrival] = []
        for candidate in candidates {
            let update = live ? estimate(candidate.occurrence, candidate.time) : nil
            let item = BoardArrival(departure: candidate, estimate: update)
            guard item.expected >= date && item.expected <= date.addingTimeInterval(86400) else { continue }
            result.append(item)
        }
        return result.sorted { a,b in
            if a.expected != b.expected { return a.expected < b.expected }
            if a.scheduled != b.scheduled { return a.scheduled < b.scheduled }
            return a.id < b.id
        }
    }
}
