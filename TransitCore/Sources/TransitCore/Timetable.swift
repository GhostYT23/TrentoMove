import Foundation

public struct TripOccurrence: Identifiable, Hashable, Sendable {
    public let trip: Trip
    public let route: Route
    public let serviceDate: String
    public let anchor: Date
    public var id: String { trip.id + "@" + serviceDate }
    public var departure: Date { anchor.addingTimeInterval(Double(trip.times.first?.departure ?? 0)) }
    public var arrival: Date { anchor.addingTimeInterval(Double(trip.times.last?.arrival ?? 0)) }
    /// The public event at the origin is a departure, not an arrival.
    public func isOrigin(_ time: StopTime) -> Bool { trip.times.first?.sequence == time.sequence }
    public func displayTime(_ time: StopTime) -> Date { scheduled(time, departure: isOrigin(time)) }
    public func scheduled(_ time: StopTime, departure: Bool = false) -> Date {
        anchor.addingTimeInterval(Double(departure ? time.departure : time.arrival))
    }
}

public struct StopDeparture: Identifiable, Sendable {
    public let occurrence: TripOccurrence
    public let time: StopTime
    public var id: String { occurrence.id + ":\(time.sequence)" }
    public var date: Date { occurrence.scheduled(time, departure: true) }
}

public enum Timetable {
    /// Includes active runs originating on the previous service day (GTFS 24:xx).
    public static func occurrences(feed: Feed, at date: Date, routeID: String? = nil, horizon: TimeInterval = 86400) -> [TripOccurrence] {
        let trips = feed.trips.filter { routeID == nil || $0.routeID == routeID }
        let maxDays = (trips.compactMap { $0.times.last?.departure }.max() ?? 86400)/86400
        let clock = feed.clock, end = date.addingTimeInterval(horizon)
        var result = [TripOccurrence]()
        for offset in -maxDays...Int(ceil(horizon/86400)) {
            let day = clock.shifted(date, days: offset)
            guard feed.covers(day) else { continue }
            let active = clock.activeServices(in: feed, on: day)
            for trip in trips where active.contains(trip.serviceID) && !trip.times.isEmpty {
                guard let route = feed.routes[trip.routeID] else { continue }
                let run = TripOccurrence(trip: trip, route: route, serviceDate: clock.key(day), anchor: clock.anchor(day))
                if run.arrival >= date && run.departure <= end { result.append(run) }
            }
        }
        return result.sorted { $0.departure == $1.departure ? $0.id < $1.id : $0.departure < $1.departure }
    }
    public static func departures(feed: Feed, stopID: String, at date: Date, routeID: String? = nil, horizon: TimeInterval = 86400) -> [StopDeparture] {
        let end = date.addingTimeInterval(horizon)
        var departures: [StopDeparture] = []
        for run in occurrences(feed: feed, at: date, routeID: routeID, horizon: horizon) {
            for time in run.trip.times where time.stopID == stopID && time.pickup == 0 {
                let item = StopDeparture(occurrence: run, time: time)
                if item.date >= date && item.date <= end { departures.append(item) }
            }
        }
        departures.sort { a, b in
            if a.date == b.date { return a.id < b.id }
            return a.date < b.date
        }
        return departures
    }
}
