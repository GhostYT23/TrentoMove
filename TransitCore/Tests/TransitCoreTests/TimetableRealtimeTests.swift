import XCTest
@testable import TransitCore

extension RoutingTests {
    func testSelectionDrops1165MinuteJourneyAndKeepsFeasibleThird() throws {
        let f = feed([trip("good", ["A","C"], [485,512]), trip("third", ["A","C"], [490,520]), trip("absurd", ["A","C"], [1640,1645])])
        // Route separately: Pareto pruning is not the presentation policy under test.
        let journeys = try f.trips.flatMap { try search(feed([$0])) }
        let selected = JourneySelection.select(journeys.reversed(), mode: .depart)
        XCTAssertEqual(selected.count, 2)
        XCTAssertTrue(selected[0].buses[0].tripID!.hasPrefix("good@"))
        XCTAssertTrue(selected[1].buses[0].tripID!.hasPrefix("third@"))
        XCTAssertTrue(selected.allSatisfy { $0.duration < 3600 })
    }
    func testSelectionRejectsLongConnectionDespiteShortBusLegs() throws {
        let f = feed([trip("a", ["A","B"], [481,490]),trip("b", ["B","C"], [550,560])])
        let routes = try search(f)
        XCTAssertFalse(routes.isEmpty)
        XCTAssertTrue(JourneySelection.select(routes, mode: .depart).isEmpty)
    }
    func testSelectionArriveByPrefersLatestDeparture() throws {
        let a = try search(feed([trip("a", ["A","C"], [481,500])]), at: date(510*60), mode: .arrive)
        let b = try search(feed([trip("b", ["A","C"], [490,505])]), at: date(510*60), mode: .arrive)
        let selected = JourneySelection.select(a+b, mode: .arrive)
        XCTAssertTrue(selected.first!.buses.first!.tripID!.hasPrefix("b@"))
        XCTAssertEqual(JourneySelection.select(a+a, mode: .arrive).count, 1)
    }
    func testTimetableExcludesRemovedServiceAndRetainsOngoingRun() {
        var f = feed([trip("one", ["A","C"], [481,500])])
        XCTAssertEqual(Timetable.occurrences(feed: f, at: date(490*60), horizon: 0).count, 1)
        f.exceptions = [ServiceException(serviceID: "daily", date: "20261027", added: false)]
        XCTAssertTrue(Timetable.occurrences(feed: f, at: date(490*60), horizon: 0).isEmpty)
    }
    func testTimetableMidnightAndRepeatedStopOccurrence() {
        var f = feed([trip("night", ["A","B","A"], [1450,1460,1470])])
        f.services = []
        f.exceptions = [ServiceException(serviceID: "daily", date: "20261026", added: true)]
        let departures = Timetable.departures(feed: f, stopID: "A", at: date(0))
        XCTAssertEqual(departures.count, 2)
        XCTAssertEqual(departures.first?.occurrence.serviceDate, "20261026")
        XCTAssertEqual(departures.first?.date, date(10*60))
        XCTAssertNotEqual(departures.first?.id, departures.last?.id)
    }
    private func sampleOccurrence() -> TripOccurrence {
        Timetable.occurrences(feed: feed([trip("one", ["A","C"], [481,500])]), at: date(), horizon: 0).first ??
        Timetable.occurrences(feed: feed([trip("one", ["A","C"], [481,500])]), at: date()).first!
    }
    private func live(delay: Any? = 0, relation: String = "SCHEDULED", stamp: Date? = nil, tripID: String = "one", day: String = "20261027", stopID: String = "A", tripRelation: String = "SCHEDULED", camel: Bool = true) throws -> RealtimeSnapshot {
        let now = stamp ?? date()
        var event: [String: Any] = [:]; if let delay { event["delay"] = delay }
        let update: [String: Any] = [camel ? "stopSequence" : "stop_sequence": 0, camel ? "stopId" : "stop_id": stopID, camel ? "scheduleRelationship" : "schedule_relationship": relation, "arrival": event, "departure": event]
        let trip: [String: Any] = [camel ? "tripId" : "trip_id": tripID, camel ? "routeId" : "route_id": "R", camel ? "startDate" : "start_date": day, camel ? "scheduleRelationship" : "schedule_relationship": tripRelation]
        let payload: [String: Any] = ["header": ["gtfsRealtimeVersion":"2.0","timestamp":String(Int(date().timeIntervalSince1970))], "entity": [[camel ? "tripUpdate" : "trip_update": ["trip": trip,"timestamp":String(Int(now.timeIntervalSince1970)),camel ? "stopTimeUpdate" : "stop_time_update":[update]]]]]
        return try RealtimeSnapshot(data: JSONSerialization.data(withJSONObject: payload))
    }
    func testRealtimeZeroNegativeAndPositiveDelays() throws {
        let run = sampleOccurrence(), time = run.trip.times[0]
        for (delay,state) in [(0,LiveState.onTime),(-120,.early),(240,.late)] {
            let estimate = try live(delay: delay).estimate(for: run, at: time, now: date())
            XCTAssertEqual(estimate.state, state)
            XCTAssertEqual(estimate.predicted, run.scheduled(time).addingTimeInterval(Double(delay)))
        }
    }
    func testRealtimeMissingDelayAndNoDataNeverBecomeOnTime() throws {
        let run = sampleOccurrence(), time = run.trip.times[0]
        XCTAssertEqual(try live(delay: nil).estimate(for: run, at: time, now: date()).state, .noData)
        XCTAssertEqual(try live(delay: 0, relation: "NO_DATA").estimate(for: run, at: time, now: date()).state, .noData)
        XCTAssertEqual(try live(delay: true).estimate(for: run, at: time, now: date()).state, .noData)
    }
    func testRealtimeOldObservationWithFreshFeedIsStale() throws {
        let run = sampleOccurrence()
        XCTAssertEqual(try live(stamp: date().addingTimeInterval(-301)).estimate(for: run, at: run.trip.times[0], now: date()).state, .stale)
        XCTAssertEqual(try live(stamp: date().addingTimeInterval(61)).estimate(for: run, at: run.trip.times[0], now: date()).state, .stale)
    }
    func testRealtimeWrongTripDayAndStopAreNotApplied() throws {
        let run = sampleOccurrence(), time = run.trip.times[0]
        XCTAssertEqual(try live(tripID: "other").estimate(for: run, at: time, now: date()).state, .noData)
        XCTAssertEqual(try live(day: "20261026").estimate(for: run, at: time, now: date()).state, .noData)
        XCTAssertEqual(try live(stopID: "B").estimate(for: run, at: time, now: date()).state, .unmatched)
    }
    func testRealtimeCancellationSkippedStopAndSnakeCase() throws {
        let run = sampleOccurrence(), time = run.trip.times[0]
        XCTAssertEqual(try live(tripRelation: "CANCELED").estimate(for: run, at: time, now: date()).state, .cancelled)
        XCTAssertEqual(try live(relation: "SKIPPED").estimate(for: run, at: time, now: date()).state, .skipped)
        XCTAssertEqual(try live(delay: "-90", camel: false).estimate(for: run, at: time, departure: true, now: date()).state, .early)
    }
    func testStreamingCSVQuotesBOMAndChunkBoundaries() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: file) }
        let long = String(repeating: "a", count: 65530)
        let text = "\u{FEFF}id,name\r\n1,\"\(long)\"\"next\nline\"\r\n2,Mesiano \"Fac.\"\r\n"
        try text.write(to: file, atomically: true, encoding: .utf8)
        var streamed = [[String:String]]()
        try CSV.scan(file: file) { streamed.append($0) }
        XCTAssertEqual(streamed, try CSV.rows(text))
    }
    func testNamespacedRealtimeIdentityRequiresExactWholeTimetable() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let tables = [
            "agency":"agency_id,agency_timezone\nremote,Europe/Rome\n",
            "routes":"route_id,route_short_name,route_type\nurban:R,5,3\n",
            "stops":"stop_id,stop_code,stop_name,stop_lat,stop_lon\nurban:A,A,A,46.07,11.12\nurban:C,C,C,46.07,11.12\n",
            "trips":"route_id,trip_id,service_id\nurban:R,urban:one,day\n",
            "calendar_dates":"service_id,date,exception_type\nday,20261027,1\n",
            "stop_times":"trip_id,stop_id,stop_sequence,arrival_time,departure_time\nurban:one,urban:A,10,08:01:00,08:01:00\nurban:one,urban:C,20,08:20:00,08:20:00\n"
        ]
        for (name, text) in tables { try text.write(to: folder.appendingPathComponent(name+".txt"), atomically: true, encoding: .utf8) }
        let f = feed([trip("one", ["A","C"], [481,500])]), run = sampleOccurrence()
        let index = try RealtimeIdentityIndex(directory: folder, local: f)
        let identity = try XCTUnwrap(index.identity(for: run))
        XCTAssertEqual(identity.tripID, "urban:one"); XCTAssertEqual(identity.sequences[0], 10)
        let data = """
        {"header":{"gtfsRealtimeVersion":"2.0","timestamp":\(Int(date().timeIntervalSince1970))},"entity":[{"tripUpdate":{"trip":{"tripId":"urban:one","routeId":"urban:R","startDate":"20261027"},"timestamp":\(Int(date().timeIntervalSince1970)),"stopTimeUpdate":[{"stopId":"urban:A","stopSequence":10,"arrival":{"delay":120}}]}}]}
        """.data(using: .utf8)!
        let realtime = try RealtimeSnapshot(data: data)
        XCTAssertEqual(realtime.estimate(for: run, at: run.trip.times[0], now: date(), identity: identity).state, .late)
        XCTAssertEqual(realtime.estimate(for: run, at: run.trip.times[0], now: date()).state, .noData)
        let wrong = tables["stop_times"]!.replacingOccurrences(of: "08:20:00", with: "08:21:00")
        try wrong.write(to: folder.appendingPathComponent("stop_times.txt"), atomically: true, encoding: .utf8)
        XCTAssertNil(try RealtimeIdentityIndex(directory: folder, local: f).identity(for: run))
    }
    func testIdentityIndexAgainstOfficialStaticFeed() throws {
        guard let path = ProcessInfo.processInfo.environment["TRENTO_GTFS_DIR"] else { throw XCTSkip("Set TRENTO_GTFS_DIR") }
        let folder = URL(fileURLWithPath: path)
        let f = try GTFSImporter.load(directory: folder)
        let index = try RealtimeIdentityIndex(directory: folder, local: f)
        let runs = Timetable.occurrences(feed: f, at: date())
        let mapped = runs.compactMap { run -> String? in
            guard let identity = index.identity(for: run) else { return nil }
            XCTAssertEqual(identity.tripID, run.trip.id)
            return identity.tripID
        }
        XCTAssertGreaterThan(mapped.count, 100)
    }
    func testLiveArrivalBoardKeepsLateBusAfterTheoreticalTimeAndOrdersByEstimate() throws {
        let f = feed([trip("late", ["A","C"], [481,500]), trip("next", ["A","C"], [483,505])])
        let candidates = Timetable.departures(feed: f, stopID: "A", at: date())
        let now = date(482*60)
        let board = ArrivalBoard.select(candidates, at: now, live: true) { run, time in
            guard run.trip.id == "late" else { return nil }
            return LiveEstimate(state: .late, predicted: run.scheduled(time).addingTimeInterval(240), delay: 240, observedAt: now)
        }
        XCTAssertEqual(Array(board.prefix(2)).map { $0.departure.occurrence.trip.id }, ["next","late"])
        XCTAssertEqual(board.first { $0.departure.occurrence.trip.id == "late" }?.expected, date(485*60))
    }
    func testArrivalBoardFutureBrowsingIgnoresRealtime() {
        let f = feed([trip("early", ["A","C"], [485,500])])
        let candidates = Timetable.departures(feed: f, stopID: "A", at: date())
        let board = ArrivalBoard.select(candidates, at: date(), live: false) { _,_ in
            XCTFail("Scheduled browsing must not query live estimates")
            return nil
        }
        XCTAssertEqual(board.first?.expected, date(485*60)); XCTAssertNil(board.first?.estimate)
    }
    func testArrivalBoardDoesNotShowEarlyBusWhoseEstimatedArrivalHasPassed() {
        let f = feed([trip("early", ["A","C"], [485,500])])
        let candidates = Timetable.departures(feed: f, stopID: "A", at: date()).filter { $0.occurrence.serviceDate == "20261027" }
        let board = ArrivalBoard.select(candidates, at: date(484*60), live: true) { run, time in
            LiveEstimate(state: .early, predicted: run.scheduled(time).addingTimeInterval(-120), delay: -120, observedAt: date(484*60))
        }
        XCTAssertTrue(board.isEmpty)
    }
    func testArrivalBoardKeepsFutureCancellationWithoutInventingPrediction() {
        let f = feed([trip("cancelled", ["A","C"], [485,500])])
        let candidates = Timetable.departures(feed: f, stopID: "A", at: date())
        let board = ArrivalBoard.select(candidates, at: date(), live: true) { _,_ in
            LiveEstimate(state: .cancelled, predicted: nil, delay: nil, observedAt: date())
        }
        XCTAssertEqual(board.first?.estimate?.state, .cancelled)
        XCTAssertNil(board.first?.estimate?.predicted)
    }
}
