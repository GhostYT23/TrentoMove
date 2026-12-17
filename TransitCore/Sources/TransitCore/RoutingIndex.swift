import Foundation

/// A snapshot's copies may share immutable routing data. Feed replaces this box
/// on edits. All access to the two lazily initialized values is under the lock.
final class RoutingCache: @unchecked Sendable {
    private let lock = NSLock()
    private var timetable: RoutingIndex?
    private var paths: TransferPaths?

    func index(for feed: Feed) -> RoutingIndex {
        lock.lock()
        defer { lock.unlock() }
        if let timetable { return timetable }
        let result = RoutingIndex(feed)
        timetable = result
        return result
    }

    func footpaths(for feed: Feed, table: RoutingIndex) throws -> TransferPaths {
        lock.lock()
        defer { lock.unlock() }
        if let paths { return paths }
        // 0.002 degrees of latitude exceeds 220 m even along a meridian.
        // Keep the exact distance check and both directed transfer rules.
        let stops = feed.stops.values.sorted { $0.coordinate.latitude < $1.coordinate.latitude }
        var result = [WalkPath]()
        func add(_ a: Stop, _ b: Stop, _ distance: Double) {
            let path = WalkPath(from: a.place, to: b.place, seconds: Int(floor(distance/2)),
                                meters: distance, verified: false)
            result.append(path)
        }
        for (i, a) in stops.enumerated() {
            try Task.checkCancellation()
            for b in stops.dropFirst(i + 1) {
                if b.coordinate.latitude - a.coordinate.latitude > 0.002 { break }
                let distance = a.coordinate.distance(to: b.coordinate)
                if distance <= 220, let from = table.stops[a.id], let to = table.stops[b.id] {
                    if table.rules[from][to]?.type != 3 { add(a, b, distance) }
                    if table.rules[to][from]?.type != 3 { add(b, a, distance) }
                }
            }
        }
        // Explicit GTFS connections may exceed the proximity radius.
        for rules in table.rules {
            for rule in rules.values where rule.type != 3 && rule.from != rule.to {
                guard let a = feed.stops[rule.from], let b = feed.stops[rule.to] else { continue }
                let distance = a.coordinate.distance(to: b.coordinate)
                if distance > 220 { add(a, b, distance) }
            }
        }
        let graph = TransferPaths(result, table: table, editable: true)
        paths = graph
        return graph
    }
}

struct RoutingIndex: Sendable {
    struct Call: Sendable {
        let stop: Int
        let arrival: Int
        let departure: Int
        let pickup: Bool
        let dropOff: Bool
    }
    struct Run: Sendable {
        let trip: Int
        let service: Int
        let calls: [Call]
    }
    let stops: [String: Int]
    let services: [String: Int]
    let runs: [Run]
    let rules: [[Int: TransferRule]]
    let maxOffset: Int

    init(_ feed: Feed) {
        let ids = Dictionary(uniqueKeysWithValues: feed.stops.keys.enumerated().map { ($1, $0) })
        var serviceIDs = [String: Int]()
        var runs = [Run]()
        runs.reserveCapacity(feed.trips.count)
        var latest = 0
        var sampleByShape = [String: Int]()
        for (i, trip) in feed.trips.enumerated() {
            guard let last = trip.times.last, feed.routes[trip.routeID] != nil else { continue }
            latest = max(latest, last.departure)
            let service = serviceIDs[trip.serviceID] ?? serviceIDs.count
            serviceIDs[trip.serviceID] = service
            // The same shape often repeats throughout a service day.
            // Treat it only as a hint. Variants can have different stops,
            // pickup permissions and times even on identical geometry.
            let sample = sampleByShape[trip.shapeID].map { runs[$0] }
            let times = sample.map { feed.trips[$0.trip].times } ?? []
            var calls = [Call]()
            calls.reserveCapacity(trip.times.count)
            for (position, time) in trip.times.enumerated() {
                let stop: Int
                if let sample, position < times.count, times[position].stopID == time.stopID {
                    stop = sample.calls[position].stop
                } else if let id = ids[time.stopID] {
                    stop = id
                } else {
                    break
                }
                calls.append(Call(stop: stop, arrival: time.arrival, departure: time.departure,
                                  pickup: time.pickup == 0, dropOff: time.dropOff == 0))
            }
            guard calls.count == trip.times.count else { continue }
            if !trip.shapeID.isEmpty { sampleByShape[trip.shapeID] = runs.count }
            runs.append(Run(trip: i, service: service, calls: calls))
        }
        var rules = Array(repeating: [Int: TransferRule](), count: ids.count)
        for rule in feed.transfers {
            if let a = ids[rule.from], let b = ids[rule.to] { rules[a][b] = rule }
        }
        stops = ids
        services = serviceIDs
        self.runs = runs
        self.rules = rules
        maxOffset = latest / 86400
    }
}

/// Keep edge indices stable as individual MapKit checks change the weights.
/// Copy-on-write makes failures and exact durations local to a single plan.
struct TransferPaths: Sendable {
    struct Edge: Sendable {
        let to: Int
        let path: Int
    }
    private(set) var paths: [WalkPath]
    private(set) var outgoing: [[Edge]]
    private var byID = [String: Int]()

    init(_ paths: [WalkPath], table: RoutingIndex, editable: Bool = false) {
        self.paths = paths
        outgoing = Array(repeating: [], count: table.stops.count)
        if editable { byID.reserveCapacity(paths.count) }
        for (i, path) in paths.enumerated() {
            guard let fromID = path.from.stopID, let toID = path.to.stopID,
                  let from = table.stops[fromID], let to = table.stops[toID], from != to else { continue }
            outgoing[from].append(Edge(to: to, path: i))
            if editable { byID[path.id] = i }
        }
    }

    mutating func update(_ path: WalkPath) {
        if let i = byID[path.id] { paths[i] = path }
    }

    mutating func remove(_ path: WalkPath, table: RoutingIndex) {
        guard let i = byID[path.id], let id = path.from.stopID, let from = table.stops[id] else { return }
        outgoing[from].removeAll { $0.path == i }
    }
}
