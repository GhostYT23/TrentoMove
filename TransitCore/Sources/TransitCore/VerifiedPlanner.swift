import Foundation

public struct PlanningResult: Sendable {
    public var journeys: [Journey]
    public var candidateStopCount: Int
    public var unavailableWalkingPaths: Int
}

public struct VerifiedJourneyPlanner: Sendable {
    public init() {}
    public func plan(feed: Feed, from: Place, to: Place, request: RoutingRequest,
                     knownPaths: [WalkPath] = [],
                     walking: @Sendable (Place, Place) async throws -> WalkPath,
                     status: @Sendable (String) async -> Void = { _ in }) async throws -> PlanningResult {
        var cache: [String: WalkPath] = [:]
        for path in knownPaths where path.verified { cache[path.coordinateKey] = path }
        func cached(_ from: Place, _ to: Place) -> WalkPath? {
            let key = WalkPath.coordinateKey(from: from, to: to)
            guard var path = cache[key] else { return nil }
            path.from = from; path.to = to; return path
        }
        func validatedWalk(_ a: Place, _ b: Place) async throws -> WalkPath {
            let path = try await walking(a, b)
            guard path.verified, path.seconds >= 0, path.meters >= 0,
                  path.from == a, path.to == b else { throw TransitError.walkingUnavailable }
            return path
        }
        guard feed.covers(request.date) else { throw TransitError.outsideCoverage }
        let origins = CandidateStops.nearby(in: feed, place: from)
        let destinations = CandidateStops.nearby(in: feed, place: to)
        guard !origins.isEmpty, !destinations.isEmpty else { throw TransitError.invalid("Scegli un luogo nell'area servita dagli autobus urbani di Trento.") }
        func candidate(from a: Place, to b: Place) -> WalkPath {
            if a.stopID != nil && a.stopID == b.stopID {
                return WalkPath(from: a, to: b, seconds: 0, meters: 0)
            }
            if let cached = cached(a, b) { return cached }
            let distance = a.coordinate.distance(to: b.coordinate)
            return WalkPath(from: a, to: b, seconds: Int(floor(distance/2)), meters: distance, verified: false)
        }
        var access = Dictionary(uniqueKeysWithValues: origins.map { stop in
            let path = candidate(from: from, to: stop.place); return (path.id, path)
        })
        var egress = Dictionary(uniqueKeysWithValues: destinations.map { stop in
            let path = candidate(from: stop.place, to: to); return (path.id, path)
        })
        var direct: WalkPath?
        if from.coordinate.distance(to: to.coordinate) < Double(request.maxWalkSeconds)*1.5 {
            direct = try? await validatedWalk(from, to)
            try Task.checkCancellation()
        }
        var failedPaths = 0
        var transfers = [String: WalkPath](), forbidden = Set<String>()
        for rule in feed.transfers where rule.type == 3 { forbidden.insert(rule.from+">"+rule.to) }
        let stops = Array(feed.stops.values)
        // These lower bounds are internal search candidates, NEVER displayed as directions.
        // Used candidates are verified via MapKit; then routing is run again with exact times.
        for source in stops {
            for destination in stops where source.id != destination.id {
                let distance = source.coordinate.distance(to: destination.coordinate)
                guard distance <= 220, !forbidden.contains(source.id+">"+destination.id) else { continue }
                let path = cached(source.place, destination.place) ?? WalkPath(from: source.place, to: destination.place,
                    seconds: Int(floor(distance/2)), meters: distance, verified: false)
                transfers[path.id] = path
            }
        }
        // Include GTFS-declared footpaths even if they exceed the proximity radius.
        for rule in feed.transfers where rule.type != 3 && rule.from != rule.to {
            guard let a = feed.stops[rule.from], let b = feed.stops[rule.to] else { continue }
            let path = cached(a.place, b.place) ?? WalkPath(from: a.place, to: b.place,
                seconds: Int(floor(a.coordinate.distance(to: b.coordinate)/2)), meters: a.coordinate.distance(to: b.coordinate), verified: false)
            transfers[path.id] = path
        }
        for pass in 0..<24 {
            try Task.checkCancellation(); await status("Confronto \(origins.count) fermate per la destinazione · \(pass+1)")
            var currentRequest = request
            if request.mode == .now { currentRequest.date = max(request.date, Date()) }
            let query = currentRequest
            let edges = Array(transfers.values), a = Array(access.values), e = Array(egress.values), d = direct
            let task = Task.detached(priority: .userInitiated) { try TransitRouter(feed: feed).route(query, access: a, egress: e, transfers: edges, direct: d) }
            let results = try await withTaskCancellationHandler(operation: { try await task.value }, onCancel: { task.cancel() })
            let top = JourneySelection.select(results, mode: request.mode)
            let unverified = top.flatMap(\.legs).compactMap(\.walk).filter { !$0.verified }
            if unverified.isEmpty {
                guard !top.isEmpty else {
                    if failedPaths > 0 { throw TransitError.walkingUnavailable }
                    if !results.isEmpty { throw TransitError.invalid("Nessun percorso ragionevole per questo orario. Prova a programmare una partenza diversa.") }
                    throw TransitError.noRoute
                }
                return PlanningResult(journeys: top, candidateStopCount: origins.count, unavailableWalkingPaths: failedPaths)
            }
            var checked = Set<String>()
            for path in unverified where checked.insert(path.id).inserted {
                await status("Verifico a piedi: \(path.from.name) → \(path.to.name)")
                do {
                    let checkedPath = try await validatedWalk(path.from, path.to)
                    if access[path.id] != nil { access[path.id] = checkedPath }
                    if egress[path.id] != nil { egress[path.id] = checkedPath }
                    if transfers[path.id] != nil { transfers[path.id] = checkedPath }
                } catch {
                    try Task.checkCancellation(); failedPaths += 1
                    access.removeValue(forKey: path.id); egress.removeValue(forKey: path.id); transfers.removeValue(forKey: path.id)
                }
            }
        }
        throw TransitError.searchLimit
    }
}
