import XCTest
@testable import TransitCore

extension RoutingTests {
    private func arrivalRun(day: String = "20261027") -> TripOccurrence {
        Timetable.occurrences(feed: feed([trip("receipt", ["A", "B", "A"], [480,490,500])]), at: date(day: day), horizon: 0).first!
    }
    private func receipt(_ run: TripOccurrence, sequence: Int = 0, delay: Int = 300,
                         uncertainty: Any? = 0, observed: Date? = nil, header: Date? = nil,
                         absolute: Bool = true, relation: String = "SCHEDULED",
                         policy: RealtimeSnapshot.ArrivalPolicy = .explicitZeroUncertainty) throws -> RealtimeSnapshot {
        let eventTime = run.scheduled(run.trip.times[sequence]).addingTimeInterval(Double(delay))
        let stamp = observed ?? eventTime.addingTimeInterval(20)
        var event: [String: Any] = ["delay": delay]
        if absolute { event["time"] = Int(eventTime.timeIntervalSince1970) }
        if let uncertainty { event["uncertainty"] = uncertainty }
        let update: [String: Any] = ["stopSequence": sequence, "stopId": run.trip.times[sequence].stopID,
                                     "scheduleRelationship": relation, "arrival": event, "departure": event]
        let payload: [String: Any] = ["header": ["gtfsRealtimeVersion": "2.0", "timestamp": Int((header ?? stamp).timeIntervalSince1970)],
            "entity": [["tripUpdate": ["trip": ["tripId": run.trip.id, "routeId": run.route.id, "startDate": run.serviceDate],
                "timestamp": Int(stamp.timeIntervalSince1970), "stopTimeUpdate": [update]]]]]
        return try RealtimeSnapshot(data: JSONSerialization.data(withJSONObject: payload), arrivalPolicy: policy)
    }
    func testBusOneObservedArrivalRetainsMeasurementUncertainty() throws {
        let run = arrivalRun(), time = run.trip.times[0]
        let estimate = try receipt(run, uncertainty: 30, policy: .busOneObservedHistory)
            .estimate(for: run, at: time, now: date(486*60))
        XCTAssertEqual(estimate.actualArrival, date(485*60))
        XCTAssertEqual(estimate.arrivalUncertainty, 30)
        XCTAssertEqual(estimate.actualDelayLabel, "+5 min di ritardo")
    }
    func testBusOneObservedArrivalAllowsUnspecifiedPrecisionWithoutTreatingItAsZero() throws {
        let run = arrivalRun(), time = run.trip.times[0]
        let estimate = try receipt(run, uncertainty: nil, policy: .busOneObservedHistory)
            .estimate(for: run, at: time, now: date(486*60))
        XCTAssertNotNil(estimate.actualArrival)
        XCTAssertNil(estimate.arrivalUncertainty)
    }
    func testGenericFeedDoesNotInheritBusOneHistoryContract() throws {
        let run = arrivalRun(), time = run.trip.times[0]
        for uncertainty: Any? in [nil, 30] {
            XCTAssertNil(try receipt(run, uncertainty: uncertainty).estimate(for: run, at: time, now: date(486*60)).actualArrival)
        }
    }
    func testBusOneMalformedUncertaintyDoesNotConfirmAnArrival() throws {
        let run = arrivalRun(), time = run.trip.times[0]
        for uncertainty: Any in [true, -1, "bad", 1.5] {
            XCTAssertNil(try receipt(run, uncertainty: uncertainty, policy: .busOneObservedHistory)
                .estimate(for: run, at: time, now: date(486*60)).actualArrival)
        }
    }
    func testBusOneForecastCannotBecomeArrivalByClockOrHeaderAlone() throws {
        let run = arrivalRun(), time = run.trip.times[0]
        for header in [date(481*60), date(483*60)] {
            let snapshot = try receipt(run, delay: 120, uncertainty: nil, observed: date(481*60), header: header, policy: .busOneObservedHistory)
            XCTAssertNil(snapshot.estimate(for: run, at: time, now: date(483*60)).actualArrival)
        }
    }
    func testBusOneNoDataSkippedAndDepartureAreNeverArrivals() throws {
        let run = arrivalRun(), time = run.trip.times[0], now = date(486*60)
        for relation in ["NO_DATA", "SKIPPED"] {
            XCTAssertNil(try receipt(run, uncertainty: nil, relation: relation, policy: .busOneObservedHistory)
                .estimate(for: run, at: time, now: now).actualArrival)
        }
        XCTAssertNil(try receipt(run, policy: .busOneObservedHistory)
            .estimate(for: run, at: time, departure: true, now: now).actualArrival)
        XCTAssertNil(try receipt(run, absolute: false, policy: .busOneObservedHistory)
            .estimate(for: run, at: time, now: now).actualArrival)
    }
    func testBusOneUncertainArrivalPreservesEarlyAndOnTimeStates() throws {
        let run = arrivalRun(), time = run.trip.times[0]
        for (delay,state,label) in [(-90,LiveState.early,"1 min 30 s di anticipo"),(0,.onTime,"In orario")] {
            let estimate = try receipt(run, delay: delay, uncertainty: 10, policy: .busOneObservedHistory)
                .estimate(for: run, at: time, now: date())
            // Zero-delay arrival has an observation 20 seconds ahead; accepted timestamp tolerance,
            // but the event itself must never be in the future.
            XCTAssertNotNil(estimate.actualArrival)
            XCTAssertEqual(estimate.state, state)
            XCTAssertEqual(estimate.actualDelayLabel, label)
        }
    }
    func testBusOneArrivalHistoryPreservesPrecisionAcrossMissingUpdates() throws {
        let run = arrivalRun(), time = run.trip.times[0]
        var history = ArrivalHistory()
        history.ingest(try receipt(run, uncertainty: 25, policy: .busOneObservedHistory)
            .estimate(for: run, at: time, now: date(486*60)), run: run, time: time)
        history.ingest(nil, run: run, time: time)
        XCTAssertEqual(history.arrival(run: run, time: time)?.arrivalUncertainty, 25)
        XCTAssertEqual(history.arrival(run: run, time: time)?.actualDelayLabel, "+5 min di ritardo")
    }
    func testConfirmedArrivalHasExactDelayAndCorrectState() throws {
        let run = arrivalRun(), time = run.trip.times[0]
        for (delay, state, label) in [(300, LiveState.late, "+5 min di ritardo"), (270, .late, "+4 min 30 s di ritardo"),
                                    (-90, .early, "1 min 30 s di anticipo"), (0, .onTime, "In orario")] {
            let actual = run.scheduled(time).addingTimeInterval(Double(delay))
            let estimate = try receipt(run, delay: delay).estimate(for: run, at: time, now: actual.addingTimeInterval(30))
            XCTAssertEqual(estimate.actualArrival, actual)
            XCTAssertEqual(estimate.state, state)
            XCTAssertEqual(estimate.delay, delay)
            XCTAssertEqual(estimate.actualDelayLabel, label)
        }
    }
    func testUnknownOrNonzeroUncertaintyDoesNotConfirmArrival() throws {
        let run = arrivalRun(), time = run.trip.times[0], now = date(486*60)
        for uncertainty: Any? in [nil, 15, true, -1] {
            let estimate = try receipt(run, uncertainty: uncertainty).estimate(for: run, at: time, now: now)
            XCTAssertNotNil(estimate.predicted)
            XCTAssertNil(estimate.actualArrival)
            XCTAssertNil(estimate.actualDelayLabel)
        }
    }
    func testElapsedForecastNeverBecomesArrivalWithoutNewObservation() throws {
        let run = arrivalRun(), time = run.trip.times[0]
        let snapshot = try receipt(run, delay: 120, observed: date(481*60))
        for now in [date(481*60), date(483*60)] {
            XCTAssertNil(snapshot.estimate(for: run, at: time, now: now).actualArrival)
        }
    }
    func testFutureArrivalCannotBeConfirmedByFutureTimestampTolerance() throws {
        let run = arrivalRun(), time = run.trip.times[0]
        let snapshot = try receipt(run, delay: 30, observed: date(480*60+40))
        XCTAssertNil(snapshot.estimate(for: run, at: time, now: date()).actualArrival)
    }
    func testArrivalNeedsAbsoluteEventAndCannotUseDeparture() throws {
        let run = arrivalRun(), time = run.trip.times[0], now = date(486*60)
        XCTAssertNil(try receipt(run, absolute: false).estimate(for: run, at: time, now: now).actualArrival)
        XCTAssertNil(try receipt(run).estimate(for: run, at: time, departure: true, now: now).actualArrival)
    }
    func testStaleOrInconsistentTimestampCannotConfirmArrival() throws {
        let run = arrivalRun(), time = run.trip.times[0]
        XCTAssertNil(try receipt(run).estimate(for: run, at: time, now: date(491*60)).actualArrival)
        XCTAssertNil(try receipt(run, header: date(484*60)).estimate(for: run, at: time, now: date(486*60)).actualArrival)
    }
    func testArrivalHistorySurvivesMissingFeedAndRejectsOlderCorrection() throws {
        let run = arrivalRun(), time = run.trip.times[0]
        var history = ArrivalHistory()
        let first = try receipt(run).estimate(for: run, at: time, now: date(486*60))
        history.ingest(first, run: run, time: time)
        history.ingest(nil, run: run, time: time)
        history.ingest(try receipt(run).estimate(for: run, at: time, now: date(492*60)), run: run, time: time)
        XCTAssertEqual(history.arrival(run: run, time: time)?.delay, 300)
        let corrected = try receipt(run, delay: 270, observed: date(487*60)).estimate(for: run, at: time, now: date(487*60))
        history.ingest(corrected, run: run, time: time)
        history.ingest(first, run: run, time: time)
        XCTAssertEqual(history.arrival(run: run, time: time)?.delay, 270)
    }
    func testArrivalHistorySeparatesRepeatedStopAndServiceDateAndPrunes() throws {
        let run = arrivalRun(), time = run.trip.times[0], tomorrow = arrivalRun(day: "20261028")
        var history = ArrivalHistory()
        history.ingest(try receipt(run).estimate(for: run, at: time, now: date(486*60)), run: run, time: time)
        XCTAssertNil(history.arrival(run: run, time: run.trip.times[2]))
        XCTAssertNil(history.arrival(run: tomorrow, time: tomorrow.trip.times[0]))
        history.retain(runIDs: [tomorrow.id])
        XCTAssertNil(history.arrival(run: run, time: time))
    }
    func testSkippedUpdateClearsPreviouslyConfirmedArrival() throws {
        let run = arrivalRun(), time = run.trip.times[0]
        var history = ArrivalHistory()
        history.ingest(try receipt(run).estimate(for: run, at: time, now: date(486*60)), run: run, time: time)
        history.ingest(try receipt(run, relation: "SKIPPED").estimate(for: run, at: time, now: date(486*60)), run: run, time: time)
        XCTAssertNil(history.arrival(run: run, time: time))
    }
    func testRailPassesThroughAllNodesWithUnequalRowHeights() {
        let nodes = [RailPoint(20,26), RailPoint(32,180), RailPoint(32,410), RailPoint(44,520)]
        let path = TransitRail.path(nodes: nodes)
        XCTAssertEqual(path.first, nodes.first); XCTAssertEqual(path.last, nodes.last)
        XCTAssertTrue(nodes.allSatisfy { path.contains($0) })
        XCTAssertTrue(zip(path, path.dropFirst()).allSatisfy { $0.y <= $1.y })
        XCTAssertEqual(path[1], RailPoint(32,46)); XCTAssertEqual(path[path.count-2], RailPoint(32,500))
    }
    func testMovingMarkerIsBetweenStopsAndStoppedMarkerIsOnNode() {
        let nodes = [RailPoint(20,26), RailPoint(32,180), RailPoint(32,410), RailPoint(44,520)]
        for index in 1..<nodes.count {
            let moving = TransitRail.marker(nodes: nodes, targetIndex: index, stopped: false)!
            XCTAssertGreaterThan(moving.y, nodes[index-1].y)
            XCTAssertLessThan(moving.y, nodes[index].y)
            XCTAssertEqual(moving.x, 32, accuracy: 0.001)
            XCTAssertEqual(TransitRail.marker(nodes: nodes, targetIndex: index, stopped: true), nodes[index])
        }
    }
    func testRailEmptySingleAndTwoStopEndpoints() {
        XCTAssertTrue(TransitRail.path(nodes: []).isEmpty)
        XCTAssertNil(TransitRail.marker(nodes: [], targetIndex: 0, stopped: true))
        let first = RailPoint(20,26), last = RailPoint(44,80)
        XCTAssertEqual(TransitRail.path(nodes: [first]), [first])
        XCTAssertEqual(TransitRail.marker(nodes: [first], targetIndex: 0, stopped: true), first)
        XCTAssertEqual(TransitRail.marker(nodes: [first], targetIndex: 0, stopped: false), RailPoint(20,8))
        let path = TransitRail.path(nodes: [first,last])
        XCTAssertEqual(path.first, first); XCTAssertEqual(path.last, last)
        XCTAssertTrue(zip(path, path.dropFirst()).allSatisfy { $0.y <= $1.y })
        XCTAssertNil(TransitRail.marker(nodes: [first,last], targetIndex: 2, stopped: false))
    }
}
