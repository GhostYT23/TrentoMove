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
        struct Endpoints: Hashable {
            let from: Coordinate
            let to: Coordinate
        }
        var cache: [Endpoints: WalkPath] = [:]
        for path in knownPaths where path.verified {
            cache[Endpoints(from: path.from.coordinate, to: path.to.coordinate)] = path
        }
        func cached(_ from: Place, _ to: Place) -> WalkPath? {
            let key = Endpoints(from: from.coordinate, to: to.coordinate)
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
        // Only cache lower bounds. Verified durations and failures are local
        // to this search, including when a new set of known paths is supplied.
        try Task.checkCancellation()
        let table = feed.routing.index(for: feed)
        let router = TransitRouter(feed: feed)
        var transfers = request.maxChanges > 0
            ? try feed.routing.footpaths(for: feed, table: table)
            : TransferPaths([], table: table)
        if !cache.isEmpty {
            for path in transfers.paths {
                if let exact = cached(path.from, path.to) { transfers.update(exact) }
            }
        }
        // "Now" must advance after each network request. A fixed date can
        // reuse the same scheduled trip instances across verification passes.
        let fixed = request.mode == .now ? nil : try router.schedule(for: request, table: table)
        for pass in 0..<24 {
            try Task.checkCancellation(); await status("Confronto \(origins.count) fermate per la destinazione · \(pass+1)")
            var currentRequest = request
            if request.mode == .now { currentRequest.date = max(request.date, Date()) }
            let query = currentRequest
            let edges = transfers, a = Array(access.values), e = Array(egress.values), d = direct
            let task = Task.detached(priority: .userInitiated) {
                try router.route(query, access: a, egress: e, graph: edges, direct: d,
                                 schedule: fixed ?? router.schedule(for: query, table: table))
            }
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
                    transfers.update(checkedPath)
                } catch {
                    try Task.checkCancellation(); failedPaths += 1
                    access.removeValue(forKey: path.id); egress.removeValue(forKey: path.id); transfers.remove(path, table: table)
                }
            }
        }
        throw TransitError.searchLimit
    }
}
