import XCTest
@testable import TransitCore

extension RoutingTests {
    private func positionedRun() -> TripOccurrence {
        Timetable.occurrences(feed: feed([trip("positioned", ["A","B","A"], [480,490,500])]), at: date()).first!
    }
    private func positions(status: Any? = "STOPPED_AT", sequence: Any? = 1, stopID: String? = "B", tripID: String = "positioned", routeID: String = "R", day: String? = "20261027", offset: Double = 0, headerOffset: Double = 0, duplicate: Bool = false, deleted: Bool = false, relationship: String = "SCHEDULED", snake: Bool = false, differential: Bool = false) throws -> VehiclePositionSnapshot {
        func key(_ camel: String, _ snakeName: String) -> String { snake ? snakeName : camel }
        var trip: [String: Any] = [key("tripId","trip_id"):tripID, key("routeId","route_id"):routeID, key("scheduleRelationship","schedule_relationship"):relationship]
        if let day { trip[key("startDate","start_date")] = day }
        var vehicle: [String: Any] = ["trip":trip,"timestamp":String(Int(date().addingTimeInterval(offset).timeIntervalSince1970))]
        if let status { vehicle[key("currentStatus","current_status")] = status }
        if let sequence { vehicle[key("currentStopSequence","current_stop_sequence")] = sequence }
        if let stopID { vehicle[key("stopId","stop_id")] = stopID }
        let entity: [String: Any] = ["vehicle":vehicle,key("isDeleted","is_deleted"):deleted]
        let data: [String: Any] = ["header":[key("gtfsRealtimeVersion","gtfs_realtime_version"):"2.0","timestamp":String(Int(date().addingTimeInterval(headerOffset).timeIntervalSince1970)),"incrementality":differential ? "DIFFERENTIAL" : "FULL_DATASET"],"entity":duplicate ? [entity,entity] : [entity]]
        return try VehiclePositionSnapshot(data: JSONSerialization.data(withJSONObject: data))
    }
    func testPositionStoppedAndNextStopStates() throws {
        let run = positionedRun()
        for (status,expected) in [("STOPPED_AT",TripProgress.Phase.atStop),("INCOMING_AT",.approaching),("IN_TRANSIT_TO",.approaching)] {
            let p = try positions(status: status).progress(for: run, now: date())
            XCTAssertEqual(p?.sequence,run.trip.times[1].sequence)
            XCTAssertEqual(p?.phase,expected)
        }
    }
    func testPositionNumericSnakeCaseAndDefaultStatus() throws {
        let run = positionedRun()
        XCTAssertEqual(try positions(status: 1, sequence: "1", snake: true).progress(for: run, now: date())?.phase,.atStop)
        XCTAssertEqual(try positions(status: nil).progress(for: run, now: date())?.phase,.approaching)
    }
    func testPositionStaleOrFutureObservationAndHeaderStayDark() throws {
        for offset in [-301.0,61.0] {
            XCTAssertNil(try positions(offset: offset).progress(for: positionedRun(), now: date()))
            XCTAssertNil(try positions(headerOffset: offset).progress(for: positionedRun(), now: date()))
        }
    }
    func testPositionWrongTripDayAndRouteStayDark() throws {
        let run = positionedRun()
        XCTAssertNil(try positions(tripID:"other").progress(for: run, now: date()))
        XCTAssertNil(try positions(routeID:"other").progress(for: run, now: date()))
        XCTAssertNil(try positions(day:"20261028").progress(for: run, now: date()))
        XCTAssertNil(try positions(day:nil).progress(for: run, now: date()))
    }
    func testPositionRepeatedStopsNeedUnambiguousIdentity() throws {
        let run = positionedRun()
        XCTAssertNil(try positions(sequence:nil,stopID:"A").progress(for: run, now: date()))
        XCTAssertEqual(try positions(sequence:2,stopID:"A").progress(for: run, now: date())?.sequence,2)
        XCTAssertNil(try positions(sequence:1,stopID:"A").progress(for: run, now: date()))
    }
    func testPositionWithoutSequenceDoesNotClaimStoppedAt() throws {
        XCTAssertEqual(try positions(sequence:nil).progress(for: positionedRun(), now: date())?.phase,.approaching)
        XCTAssertNil(try positions(sequence:nil,stopID:nil).progress(for: positionedRun(), now: date()))
    }
    func testPositionDeletedDuplicateCancelledAndUnknownStatesStayDark() throws {
        let run = positionedRun()
        XCTAssertNil(try positions(deleted:true).progress(for: run, now: date()))
        XCTAssertNil(try positions(duplicate:true).progress(for: run, now: date()))
        XCTAssertNil(try positions(relationship:"CANCELED").progress(for: run, now: date()))
        XCTAssertNil(try positions(status:"UNKNOWN").progress(for: run, now: date()))
        XCTAssertNil(try positions(status:true).progress(for: run, now: date()))
        XCTAssertNil(try positions(sequence:true).progress(for: run, now: date()))
        XCTAssertNil(try positions(sequence:-1).progress(for: run, now: date()))
    }
    func testPositionMapsRemoteStopAndSequenceBeforeHighlighting() throws {
        let run = positionedRun()
        let identity = RealtimeIdentity(tripID:"remote",routeID:"remoteRoute",stopIDs:["A":"remoteA","B":"remoteB"],sequences:[0:10,1:20,2:30])
        let snapshot = try positions(sequence:20,stopID:"remoteB",tripID:"remote",routeID:"remoteRoute")
        XCTAssertNil(snapshot.progress(for:run,now:date()))
        XCTAssertEqual(snapshot.progress(for:run,identity:identity,now:date())?.sequence,1)
    }
    func testPositionMissingDataNeverFallsBackToSchedule() throws {
        let snapshot = try VehiclePositionSnapshot(data: JSONSerialization.data(withJSONObject:["header":["gtfsRealtimeVersion":"2.0","timestamp":Int(date().timeIntervalSince1970)],"entity":[]]))
        XCTAssertNil(snapshot.progress(for: positionedRun(), now: date(485*60)))
        XCTAssertThrowsError(try positions(differential:true))
    }
}
