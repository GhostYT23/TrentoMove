import Foundation

/// Round-based timetable scan. Each round boards one more vehicle; individual trip
/// scanning handles overtaking and variants without RAPTOR's non-overtaking assumption.
/// Pareto labels retain time, walking and (in arrive-by mode) departure time.
public struct TransitRouter: Sendable {
    public var feed: Feed
    public init(feed: Feed) { self.feed = feed }
    private struct Label {
        var time: Date
        var legs: [Leg]
        var walking: Int
        var lastTrip: String?
        var start: Date { legs.first?.departure ?? time }
    }
    private struct ScheduledTrip {
        var trip: Trip
        var anchor: Date
        var key: String
    }
    public func route(_ request: RoutingRequest, access: [WalkPath], egress: [WalkPath],
                      transfers: [WalkPath], direct: WalkPath? = nil) throws -> [Journey] {
        guard feed.covers(request.date) else { throw TransitError.outsideCoverage }
        let reverse = request.mode == .arrive || request.mode == .last
        let lower = reverse ? request.date.addingTimeInterval(-24*3600) : request.date
        let upper = reverse ? request.date : request.date.addingTimeInterval(24*3600)
        let clock = feed.clock
        let maxOffset = (feed.trips.flatMap { $0.times.suffix(1).map(\.departure) }.max() ?? 86400) / 86400
        var scheduled = [ScheduledTrip]()
        // Include previous service days for 24:xx (and longer) times.
        for offset in -(maxOffset+1)...2 {
            let day = clock.shifted(lower, days: offset), dayKey = clock.key(day)
            guard dayKey >= feed.start && dayKey <= feed.end else { continue }
            let active = clock.activeServices(in: feed, on: day), anchor = clock.anchor(day)
            for trip in feed.trips where active.contains(trip.serviceID) {
                guard let first = trip.times.first, let last = trip.times.last,
                      anchor.addingTimeInterval(Double(last.arrival)) >= lower,
                      anchor.addingTimeInterval(Double(first.departure)) <= upper else { continue }
                scheduled.append(ScheduledTrip(trip: trip, anchor: anchor, key: trip.id+"@"+dayKey))
            }
        }
        var rules = [String: TransferRule]()
        for rule in feed.transfers { rules[rule.from+">"+rule.to] = rule }
        let transferMap = Dictionary(grouping: transfers, by: { $0.from.stopID ?? "" })
        let egressMap = Dictionary(grouping: egress, by: { $0.from.stopID ?? "" })
        func dominates(_ a: Label, _ b: Label) -> Bool {
            a.time <= b.time && a.walking <= b.walking && (!reverse || a.start >= b.start)
        }
        func add(_ label: Label, stop: String, to labels: inout [String: [Label]]) {
            guard label.walking <= request.maxWalkSeconds, label.time <= upper else { return }
            var existing = labels[stop] ?? []
            // Preserve the alighting stop context for transfer restrictions; staying
            // on the same vehicle is handled by the individual trip scan.
            if existing.contains(where: { $0.legs.last(where: { $0.kind == .bus })?.to.stopID == label.legs.last(where: { $0.kind == .bus })?.to.stopID && dominates($0, label) }) { return }
            existing.removeAll { $0.legs.last(where: { $0.kind == .bus })?.to.stopID == label.legs.last(where: { $0.kind == .bus })?.to.stopID && dominates(label, $0) }
            existing.append(label); labels[stop] = existing
        }
        var previous = [String: [Label]](), journeys = [Journey]()
        for path in access where path.seconds <= request.maxWalkSeconds {
            guard let stop = path.to.stopID else { continue }
            add(Label(time: lower.addingTimeInterval(Double(path.seconds)), legs: [.walking(path, at: lower)], walking: path.seconds), stop: stop, to: &previous)
        }
        if let direct, direct.seconds <= request.maxWalkSeconds {
            let start = reverse ? upper.addingTimeInterval(-Double(direct.seconds)) : lower
            journeys.append(Journey(legs: [.walking(direct, at: start)]))
        }
        for round in 0...max(0, min(2, request.maxChanges)) {
            try Task.checkCancellation()
            var alighted = [String: [Label]]()
            for (index, scheduledTrip) in scheduled.enumerated() {
                if index % 128 == 0 { try Task.checkCancellation() }
                let trip = scheduledTrip.trip, anchor = scheduledTrip.anchor
                guard let route = feed.routes[trip.routeID] else { continue }
                var boarded: [(Label, Int)] = []
                for (position, time) in trip.times.enumerated() {
                    let arrival = anchor.addingTimeInterval(Double(time.arrival)), departure = anchor.addingTimeInterval(Double(time.departure))
                    if time.dropOff == 0, let to = feed.stops[time.stopID] {
                        for (base, boardingIndex) in boarded where position > boardingIndex {
                            let first = trip.times[boardingIndex], from = feed.stops[first.stopID]!
                            let intermediate = Array(trip.times[boardingIndex...position]).compactMap { feed.stops[$0.stopID] }
                            // GTFS without shapes: only stop markers are shown; no invented road polyline.
                            let points: [Coordinate] = [] // Geometry is attached only after Pareto pruning.
                            let leg = Leg(kind: .bus, from: from.place, to: to.place,
                                departure: anchor.addingTimeInterval(Double(first.departure)), arrival: arrival,
                                tripID: scheduledTrip.key, route: route,
                                headsign: trip.headsign.isEmpty ? feed.stops[trip.times.last!.stopID]?.name : trip.headsign,
                                stops: intermediate, points: points)
                            add(Label(time: arrival, legs: base.legs + [leg], walking: base.walking, lastTrip: scheduledTrip.key), stop: time.stopID, to: &alighted)
                        }
                    }
                    guard time.pickup == 0 else { continue } // No on-demand boarding without a booking flow.
                    for var base in previous[time.stopID] ?? [] {
                        guard base.lastTrip != scheduledTrip.key else { continue }
                        var buffer = round == 0 ? request.boardingBuffer : request.transferBuffer
                        if round > 0, let lastBus = base.legs.last(where: { $0.kind == .bus }), let from = lastBus.to.stopID {
                            if let rule = rules[from+">"+time.stopID] {
                                if rule.type == 3 { continue }
                                let walked = base.time.timeIntervalSince(lastBus.arrival)
                                buffer = max(buffer, rule.minimum - Int(walked))
                            }
                        }
                        guard base.time.addingTimeInterval(Double(buffer)) <= departure, departure <= upper else { continue }
                        if reverse && round == 0, let path = base.legs.first?.walk {
                            let leave = departure.addingTimeInterval(-Double(buffer + path.seconds))
                            base.legs = [.walking(path, at: leave)]; base.time = leave.addingTimeInterval(Double(path.seconds))
                        }
                        // At a given point on this vehicle all boarded labels have identical future times.
                        if boarded.contains(where: { $0.0.walking <= base.walking && (!reverse || $0.0.start >= base.start) }) { continue }
                        boarded.removeAll { base.walking <= $0.0.walking && (!reverse || base.start >= $0.0.start) }
                        boarded.append((base, position))
                    }
                }
            }
            var next = alighted
            for (stop, labels) in alighted {
                for label in labels {
                    for path in egressMap[stop] ?? [] where label.walking + path.seconds <= request.maxWalkSeconds {
                        let last = Leg.walking(path, at: label.time)
                        if last.arrival <= upper { journeys.append(Journey(legs: label.legs + [last])) }
                    }
                    for path in transferMap[stop] ?? [] {
                        guard let to = path.to.stopID, rules[stop+">"+to]?.type != 3 else { continue }
                        let leg = Leg.walking(path, at: label.time)
                        add(Label(time: leg.arrival, legs: label.legs + [leg], walking: label.walking + path.seconds, lastTrip: label.lastTrip), stop: to, to: &next)
                    }
                }
            }
            previous = next
        }
        let tripsByID = Dictionary(uniqueKeysWithValues: feed.trips.map { ($0.id, $0) })
        return Self.rank(journeys, arriveBy: reverse).map { journey in
            var result = journey
            for i in result.legs.indices where result.legs[i].kind == .bus {
                let leg = result.legs[i]
                if let instance = leg.tripID, let id = instance.split(separator: "@").first,
                   let trip = tripsByID[String(id)] {
                    result.legs[i].points = shapeSegment(trip: trip, from: leg.from.coordinate, to: leg.to.coordinate)
                }
            }
            return result
        }
    }
    private func shapeSegment(trip: Trip, from: Coordinate, to: Coordinate) -> [Coordinate] {
        guard let shape = feed.shapes[trip.shapeID], shape.count > 1 else { return [] }
        guard let start = shape.indices.min(by: { shape[$0].distance(to: from) < shape[$1].distance(to: from) }) else { return [] }
        guard let end = shape.indices.filter({ $0 >= start }).min(by: { shape[$0].distance(to: to) < shape[$1].distance(to: to) }), end > start else { return [] }
        return Array(shape[start...end])
    }
    public static func rank(_ input: [Journey], arriveBy: Bool) -> [Journey] {
        var unique = [Journey](), seen = Set<String>()
        for journey in input where !journey.legs.isEmpty {
            if seen.insert(journey.id).inserted { unique.append(journey) }
        }
        func dominates(_ a: Journey, _ b: Journey) -> Bool {
            let timeOK = arriveBy ? a.departure >= b.departure : a.arrival <= b.arrival
            let timeStrict = arriveBy ? a.departure > b.departure : a.arrival < b.arrival
            return timeOK && a.changes <= b.changes && a.walkSeconds <= b.walkSeconds && (timeStrict || a.changes < b.changes || a.walkSeconds < b.walkSeconds)
        }
        return unique.filter { b in !unique.contains { dominates($0, b) } }.sorted {
            if arriveBy && $0.departure != $1.departure { return $0.departure > $1.departure }
            if $0.arrival != $1.arrival { return $0.arrival < $1.arrival }
            if $0.changes != $1.changes { return $0.changes < $1.changes }
            return $0.walkSeconds < $1.walkSeconds
        }
    }
}
