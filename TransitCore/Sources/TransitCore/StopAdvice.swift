import Foundation

/// A direction belongs to a boarding point AND a trip pattern, not to a stop name
/// or a global interpretation of GTFS direction_id.
public struct StopDirection: Identifiable, Hashable, Sendable {
    public var route: Route
    public var headsign: String
    public var nextStop: Stop
    public var tripCount: Int
    public var id: String { route.id + "|" + headsign + "|" + nextStop.id }
}
public struct StopDirectionIndex: Sendable {
    private var byStop: [String: [StopDirection]] = [:]
    public init() {}
    public init(feed: Feed) {
        var grouped: [String: [String: StopDirection]] = [:]
        for trip in feed.trips {
            guard let route = feed.routes[trip.routeID], let terminal = trip.times.last.flatMap({ feed.stops[$0.stopID] }), trip.times.count > 1 else { continue }
            let headsign = trip.headsign.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? terminal.name : trip.headsign
            for i in 0..<(trip.times.count-1) where trip.times[i].pickup == 0 {
                let point = trip.times[i]
                guard let next = feed.stops[trip.times[i+1].stopID] else { continue }
                var direction = StopDirection(route: route, headsign: headsign, nextStop: next, tripCount: 0)
                direction.tripCount = (grouped[point.stopID]?[direction.id]?.tripCount ?? 0) + 1
                grouped[point.stopID, default: [:]][direction.id] = direction
            }
        }
        byStop = grouped.mapValues { values in
            values.values.sorted {
                if $0.tripCount != $1.tripCount { return $0.tripCount > $1.tripCount }
                return $0.id < $1.id
            }
        }
    }
    /// All patterns in the feed; not a promise that a particular trip runs today.
    public func directions(at stopID: String) -> [StopDirection] { byStop[stopID] ?? [] }
    public func summary(at stopID: String) -> String {
        let directions = directions(at: stopID)
        guard !directions.isEmpty else { return "Nessuna direzione di salita disponibile" }
        var seen = Set<String>()
        let destinations = directions.map(\.headsign).filter { seen.insert($0).inserted }
        return "Verso " + destinations.prefix(2).joined(separator: " / ") + (destinations.count > 2 ? " · altre direzioni" : "")
    }
}

public enum CandidateStops {
    /// Keep opposite boarding points separate; do not truncate to the nearest N.
    /// An explicitly selected stop still means that exact boarding point.
    public static func nearby(in feed: Feed, place: Place, radius: Double = 1200) -> [Stop] {
        if let id = place.stopID { return feed.stops[id].map { [$0] } ?? [] }
        return feed.stops.values.compactMap { stop -> (stop: Stop, distance: Double)? in
            let distance = stop.coordinate.distance(to: place.coordinate)
            return distance <= radius ? (stop, distance) : nil
        }.sorted {
            $0.distance == $1.distance ? $0.stop.id < $1.stop.id : $0.distance < $1.distance
        }.map(\.stop)
    }
}

public struct BoardingAdvice: Sendable {
    public var stop: Stop
    public var route: Route
    public var headsign: String
    public var nextStop: Stop?
    public var walkingSeconds: Int
    public var walkingMeters: Double
    public var waitingSeconds: Int
    public var departure: Date
    public var arrival: Date
    public var changes: Int
    public init?(journey: Journey) {
        guard let index = journey.legs.firstIndex(where: { $0.kind == .bus }) else { return nil }
        let bus = journey.legs[index]
        guard let stop = bus.stops.first, let route = bus.route else { return nil }
        self.stop = stop; self.route = route; headsign = bus.headsign ?? bus.to.name
        nextStop = bus.stops.dropFirst().first
        let access = journey.legs.prefix(index)
        walkingSeconds = access.reduce(0) { $0 + ($1.walk?.seconds ?? 0) }
        walkingMeters = access.reduce(0) { $0 + ($1.walk?.meters ?? 0) }
        waitingSeconds = max(0, Int(bus.departure.timeIntervalSince(access.last?.arrival ?? bus.departure)))
        departure = bus.departure; arrival = journey.arrival; changes = journey.changes
    }
}

public extension WalkPath {
    var coordinateKey: String { Self.coordinateKey(from: from, to: to) }
    static func coordinateKey(from: Place, to: Place) -> String {
        "\(from.coordinate.latitude),\(from.coordinate.longitude)>\(to.coordinate.latitude),\(to.coordinate.longitude)"
    }
}
