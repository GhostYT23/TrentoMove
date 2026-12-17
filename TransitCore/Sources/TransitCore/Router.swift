import Foundation

/// Round-based timetable scan. Each round boards one more vehicle; individual trip
/// scanning handles overtaking and variants without RAPTOR's non-overtaking assumption.
/// Pareto labels retain time, walking and (in arrive-by mode) departure time.
public struct TransitRouter: Sendable {
    public var feed: Feed
    public init(feed: Feed) { self.feed = feed }
    // Keep references into the request and timetable instead of building legs
    // and copying all intermediate stops for every potential alighting.
    private struct Ride {
        let trip: Int
        let board: Int
        let alight: Int
        let previous: Int?
        let walk: Int?
    }
    private struct Label {
        var time: Date
        var start: Date
        var walking: Int
        var ride: Int?
        var walk: Int?
    }
    struct ScheduledTrip {
        let run: RoutingIndex.Run
        let anchor: Date
        let day: String
    }
    private struct Finish {
        let label: Label
        let exit: Int
        let arrival: Date
        let walking: Int
        let changes: Int
    }
    public func route(_ request: RoutingRequest, access: [WalkPath], egress: [WalkPath],
                      transfers: [WalkPath], direct: WalkPath? = nil) throws -> [Journey] {
        try Task.checkCancellation()
        let table = feed.routing.index(for: feed)
        let graph = TransferPaths(request.maxChanges > 0 ? transfers : [], table: table)
        return try route(request, access: access, egress: egress, graph: graph, direct: direct,
                         schedule: schedule(for: request, table: table))
    }

    struct Schedule: Sendable {
        let trips: [ScheduledTrip]
        let lower: Date
        let upper: Date
    }

    func schedule(for request: RoutingRequest, table: RoutingIndex) throws -> Schedule {
        guard feed.covers(request.date) else { throw TransitError.outsideCoverage }
        let reverse = request.mode == .arrive || request.mode == .last
        let lower = reverse ? request.date.addingTimeInterval(-24*3600) : request.date
        let upper = reverse ? request.date : request.date.addingTimeInterval(24*3600)
        let clock = feed.clock
        try Task.checkCancellation()
        var scheduled = [ScheduledTrip]()
        // Include previous service days for 24:xx (and longer) times.
        for offset in -(table.maxOffset+1)...2 {
            let day = clock.shifted(lower, days: offset), dayKey = clock.key(day)
            guard dayKey >= feed.start && dayKey <= feed.end else { continue }
            let anchor = clock.anchor(day)
            if anchor > upper || anchor.addingTimeInterval(Double((table.maxOffset+1)*86400)) < lower { continue }
            var active = Array(repeating: false, count: table.services.count)
            for service in clock.activeServices(in: feed, on: day) {
                if let id = table.services[service] { active[id] = true }
            }
            for run in table.runs where active[run.service] {
                guard anchor.addingTimeInterval(Double(run.calls.last!.arrival)) >= lower,
                      anchor.addingTimeInterval(Double(run.calls.first!.departure)) <= upper else { continue }
                scheduled.append(ScheduledTrip(run: run, anchor: anchor, day: dayKey))
            }
        }
        return Schedule(trips: scheduled, lower: lower, upper: upper)
    }

    func route(_ request: RoutingRequest, access: [WalkPath], egress: [WalkPath],
               graph: TransferPaths, direct: WalkPath?, schedule: Schedule) throws -> [Journey] {
        let table = feed.routing.index(for: feed)
        let count = table.stops.count
        let transfers = graph.paths
        let reverse = request.mode == .arrive || request.mode == .last
        let lower = schedule.lower, upper = schedule.upper
        let scheduled = schedule.trips
        let lastRound = max(0, min(2, request.maxChanges))
        var egressMap = Array(repeating: [Int](), count: count)
        for (i, path) in egress.enumerated() {
            if let id = path.from.stopID, let stop = table.stops[id] { egressMap[stop].append(i) }
        }
        var rides = [Ride]()
        var previous = Array(repeating: [Label](), count: count), journeys = [Journey]()
        var finishes = [Finish]()
        func dominates(_ a: Label, _ b: Label) -> Bool {
            a.time <= b.time && a.walking <= b.walking && (!reverse || a.start >= b.start)
        }
        func insert(_ label: Label, into list: inout [Label]) {
            if list.contains(where: { dominates($0, label) }) { return }
            list.removeAll { dominates(label, $0) }
            list.append(label)
        }
        for (i, path) in access.enumerated() where path.seconds <= request.maxWalkSeconds {
            let time = lower.addingTimeInterval(Double(path.seconds))
            guard let id = path.to.stopID, let stop = table.stops[id], time <= upper else { continue }
            insert(Label(time: time.addingTimeInterval(Double(request.boardingBuffer)), start: lower, walking: path.seconds, walk: i), into: &previous[stop])
        }
        if let direct, direct.seconds <= request.maxWalkSeconds {
            let start = reverse ? upper.addingTimeInterval(-Double(direct.seconds)) : lower
            journeys.append(Journey(legs: [.walking(direct, at: start)]))
        }
        func better(_ a: Finish, _ b: Finish) -> Bool {
            let timeOK = reverse ? a.label.start >= b.label.start : a.arrival <= b.arrival
            let strict = reverse ? a.label.start > b.label.start : a.arrival < b.arrival
            return timeOK && a.walking <= b.walking && a.changes <= b.changes
                && (strict || a.walking < b.walking || a.changes < b.changes)
        }
        // A trip in a later round always costs at least one more change.
        // With non-negative walking and waiting, it cannot recover time or
        // walking already spent. Use only finished, earlier rounds as bounds.
        let canBound = request.transferBuffer >= 0 && transfers.allSatisfy { $0.seconds >= 0 }
            && egress.allSatisfy { $0.seconds >= 0 }
        for round in 0...lastRound {
            try Task.checkCancellation()
            if previous.allSatisfy(\.isEmpty) { break }
            let deadline = canBound && !reverse
                ? finishes.filter { $0.walking == 0 }.map(\.arrival).min() ?? upper
                : upper
            var alighted = Array(repeating: [Label](), count: count)
            var boarded = [(label: Label, position: Int)]()
            for (index, service) in scheduled.enumerated() {
                if index % 128 == 0 { try Task.checkCancellation() }
                let anchor = service.anchor
                let calls = service.run.calls
                if anchor.addingTimeInterval(Double(calls[0].departure)) > deadline { continue }
                // On the last vehicle only a stop with an exit can be useful.
                var last = calls.count - 1
                if round == lastRound {
                    while last > 0 && (!calls[last].dropOff || egressMap[calls[last].stop].isEmpty) { last -= 1 }
                    if last == 0 { continue }
                }
                boarded.removeAll(keepingCapacity: true)
                var best: (label: Label, position: Int)?
                for position in 0...last {
                    let time = calls[position]
                    let stop = time.stop
                    if time.dropOff, (best != nil || !boarded.isEmpty), (round < lastRound || !egressMap[stop].isEmpty) {
                        let arrival = anchor.addingTimeInterval(Double(time.arrival))
                        if arrival > deadline { break }
                        func alight(_ base: Label, _ board: Int) {
                            var label = Label(time: arrival, start: base.start, walking: base.walking)
                            if alighted[stop].contains(where: { dominates($0, label) }) { return }
                            label.ride = rides.count
                            rides.append(Ride(trip: index, board: board, alight: position, previous: base.ride, walk: base.walk))
                            alighted[stop].removeAll { dominates(label, $0) }
                            alighted[stop].append(label)
                        }
                        if let best { alight(best.label, best.position) }
                        else { for (base, board) in boarded { alight(base, board) } }
                    }
                    guard position < last, time.pickup, !previous[stop].isEmpty else { continue }
                    let departure = anchor.addingTimeInterval(Double(time.departure))
                    if departure > deadline { break }
                    if !reverse {
                        // Future arrival times on this vehicle are identical.
                        // A single least-walking boarding is sufficient.
                        if best?.label.walking == 0 { continue }
                        for base in previous[stop] where base.walking < (best?.label.walking ?? Int.max) && base.time <= departure {
                            if let ride = base.ride, rides[ride].trip == index { continue }
                            best = (base, position)
                        }
                        continue
                    }
                    for var base in previous[stop] where base.time <= departure {
                        if let ride = base.ride, rides[ride].trip == index { continue }
                        if round == 0 {
                            base.start = departure.addingTimeInterval(-Double(request.boardingBuffer + base.walking))
                        }
                        if boarded.contains(where: { $0.label.walking <= base.walking && $0.label.start >= base.start }) { continue }
                        boarded.removeAll { base.walking <= $0.label.walking && base.start >= $0.label.start }
                        boarded.append((base, position))
                    }
                }
            }
            previous = Array(repeating: [], count: count)
            for (stop, labels) in alighted.enumerated() where !labels.isEmpty {
                try Task.checkCancellation()
                for i in egressMap[stop] {
                    let path = egress[i]
                    for label in labels where label.walking + path.seconds <= request.maxWalkSeconds {
                        let arrival = label.time.addingTimeInterval(Double(path.seconds))
                        guard arrival <= upper else { continue }
                        let end = Finish(label: label, exit: i, arrival: arrival, walking: label.walking + path.seconds, changes: round)
                        guard !finishes.contains(where: { better($0, end) }) else { continue }
                        finishes.removeAll { better(end, $0) }
                        finishes.append(end)
                    }
                }
            }
            guard round < lastRound else { continue }
            // Always enqueue same-stop changes first, as in the original
            // scan. An equally good walk must not displace a direct change.
            func connect(from stop: Int, to: Int, walk: Int?) {
                let rule = table.rules[stop][to]
                guard rule?.type != 3 else { return }
                let seconds = walk.map { transfers[$0].seconds } ?? 0
                let buffer = max(request.transferBuffer, rule.map { $0.minimum - seconds } ?? request.transferBuffer)
                for var label in alighted[stop] where label.walking + seconds <= request.maxWalkSeconds {
                    label.walking += seconds
                    label.time.addTimeInterval(Double(seconds + buffer))
                    label.walk = walk
                    guard label.time <= upper else { continue }
                    if canBound && finishes.contains(where: {
                        $0.walking <= label.walking && (reverse ? $0.label.start >= label.start : $0.arrival <= label.time)
                    }) { continue }
                    previous[to].append(label)
                }
            }
            for stop in alighted.indices where !alighted[stop].isEmpty {
                connect(from: stop, to: stop, walk: nil)
            }
            for stop in alighted.indices where !alighted[stop].isEmpty {
                for edge in graph.outgoing[stop] { connect(from: stop, to: edge.to, walk: edge.path) }
            }
        }
        for end in finishes {
            var legs = [Leg.walking(egress[end.exit], at: end.label.time)]
            var cursor = end.label.ride
            while let i = cursor {
                let ride = rides[i], service = scheduled[ride.trip], trip = feed.trips[service.run.trip]
                let first = trip.times[ride.board], last = trip.times[ride.alight]
                let from = feed.stops[first.stopID]!, to = feed.stops[last.stopID]!
                legs.append(Leg(kind: .bus, from: from.place, to: to.place,
                    departure: service.anchor.addingTimeInterval(Double(first.departure)),
                    arrival: service.anchor.addingTimeInterval(Double(last.arrival)),
                    tripID: trip.id + "@" + service.day, route: feed.routes[trip.routeID],
                    headsign: trip.headsign.isEmpty ? feed.stops[trip.times.last!.stopID]?.name : trip.headsign,
                    stops: trip.times[ride.board...ride.alight].compactMap { feed.stops[$0.stopID] },
                    points: shapeSegment(trip: trip, from: from.coordinate, to: to.coordinate)))
                if let walk = ride.walk {
                    if let parent = ride.previous {
                        let prior = rides[parent], bus = scheduled[prior.trip]
                        let time = bus.anchor.addingTimeInterval(Double(bus.run.calls[prior.alight].arrival))
                        legs.append(.walking(transfers[walk], at: time))
                    } else {
                        legs.append(.walking(access[walk], at: end.label.start))
                    }
                }
                cursor = ride.previous
            }
            journeys.append(Journey(legs: legs.reversed()))
        }
        return Self.rank(journeys, arriveBy: reverse)
    }
    private func shapeSegment(trip: Trip, from: Coordinate, to: Coordinate) -> [Coordinate] {
        guard let shape = feed.shapes[trip.shapeID], shape.count > 1 else { return [] }
        func nearest(_ point: Coordinate, startingAt first: Int) -> Int {
            var best = first, distance = Double.infinity
            for i in first..<shape.count {
                let current = shape[i].distance(to: point)
                if current < distance { best = i; distance = current }
            }
            return best
        }
        let start = nearest(from, startingAt: 0), end = nearest(to, startingAt: start)
        guard end > start else { return [] }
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
