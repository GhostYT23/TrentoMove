import XCTest
@testable import TransitCore

extension RoutingTests {
    private var trackingNow: Date { date(491 * 60) }
    private var trackingRun: TripOccurrence {
        Timetable.occurrences(feed: feed([trip("bus", ["A","B","C"], [480,485,500])]), at: date()).first!
    }

    private func updates(delay: Int? = 120, uncertainty: Int = 600, day: String = "20261027",
                         vehicle: String = "v", status: String = "SCHEDULED", stopStatus: String = "SCHEDULED",
                         start: String = "08:00:00", duplicate: Bool = false,
                         policy: RealtimeSnapshot.ArrivalPolicy = .busOneObservedHistory) throws -> RealtimeSnapshot {
        let stamp = Int(trackingNow.timeIntervalSince1970)
        let origin = ["time": stamp, "delay": 660, "uncertainty": uncertainty]
        let rows: [[String:Any]] = [
            ["stop_sequence": 0, "stop_id": "A", "arrival": origin, "departure": origin],
            ["stop_sequence": 1, "stop_id": "B", "arrival": ["time": stamp+8, "delay": 368, "uncertainty": 600]],
            ["stop_sequence": 2, "stop_id": "C", "schedule_relationship": stopStatus,
             "arrival": ["time": stamp+720, "delay": 180, "uncertainty": 600]]
        ]
        let descriptor = ["trip_id": "bus", "route_id": "R", "start_date": day,
                          "start_time": start, "schedule_relationship": status]
        var update: [String:Any] = ["trip": descriptor, "vehicle": ["id": vehicle], "timestamp": stamp, "stop_time_update": rows]
        if let delay { update["delay"] = delay }
        let entity = ["trip_update": update]
        let root: [String:Any] = ["header": ["gtfs_realtime_version":"2.0","timestamp":stamp],
                                  "entity": duplicate ? [entity, entity] : [entity]]
        return try RealtimeSnapshot(data: JSONSerialization.data(withJSONObject: root), arrivalPolicy: policy)
    }

    private func vehiclePosition(vehicle: String = "v", day: String? = nil, offset: Int = 0,
                                 longitude: Double = 11.0025) throws -> VehiclePositionSnapshot {
        let stamp = Int(trackingNow.timeIntervalSince1970) + offset
        var trip = ["trip_id": "bus", "route_id": "R"]
        if let day { trip["start_date"] = day }
        let entry: [String:Any] = ["trip":trip, "vehicle":["id": vehicle], "timestamp":stamp,
                                  "current_stop_sequence":2, "stop_id":"C", "current_status":"IN_TRANSIT_TO",
                                  "position":["latitude":46.0,"longitude":longitude]]
        let root: [String:Any] = ["header":["gtfs_realtime_version":"2.0","timestamp":stamp], "entity":[["vehicle":entry]]]
        return try VehiclePositionSnapshot(data: JSONSerialization.data(withJSONObject: root))
    }

    func testElevenMinuteProjectionIsNotAConfirmedArrivalOrTheTwoMinuteTripDelay() throws {
        let snapshot = try updates(), run = trackingRun
        let delay = try XCTUnwrap(snapshot.tripDelay(for: run, now: trackingNow))
        XCTAssertEqual(delay, 120)
        XCTAssertEqual(LiveEstimate.tripDelayLabel(delay), "Ritardo corsa +2 min")
        for stop in run.trip.times.prefix(2) {
            let value = snapshot.estimate(for: run, at: stop, now: trackingNow)
            XCTAssertEqual(value.state, .noData)
            XCTAssertNil(value.predicted)
            XCTAssertNil(value.actualArrival)
        }
        XCTAssertNil(snapshot.estimate(for: run, at: run.trip.times[0], departure: true, now: trackingNow).delay)
        let future = snapshot.estimate(for: run, at: run.trip.times[2], now: trackingNow)
        XCTAssertEqual(future.delay, 180)
        XCTAssertNil(future.actualArrival)
    }

    func testGenuinePassageAndGenericProviderKeepTheirIndividualStopTimes() throws {
        let run = trackingRun, first = run.trip.times[0]
        let actual = try updates(uncertainty: 30).estimate(for: run, at: first, now: trackingNow)
        XCTAssertEqual(actual.actualArrival, trackingNow)
        XCTAssertEqual(actual.delay, 660)
        let generic = try updates(policy: .explicitZeroUncertainty).estimate(for: run, at: first, now: trackingNow)
        XCTAssertEqual(generic.delay, 660)
        XCTAssertNil(generic.actualArrival)
    }

    func testMissingAndUntrustedTripDelaysStayUnknown() throws {
        let run = trackingRun
        for snapshot in try [updates(delay: nil), updates(delay: 86401), updates(day: "20261028"),
                             updates(status: "CANCELED"), updates(start: "08:10:00"), updates(duplicate: true)] {
            XCTAssertNil(snapshot.tripDelay(for: run, now: trackingNow))
        }
        XCTAssertNil(try updates().tripDelay(for: run, now: trackingNow.addingTimeInterval(301)))
        XCTAssertEqual(try updates(delay: 0).tripDelay(for: run, now: trackingNow), 0)
        XCTAssertEqual(try updates(delay: -60).tripDelay(for: run, now: trackingNow), -60)
    }

    func testUndatedVehicleNeedsDatedMatchingBusOneTrip() throws {
        let run = trackingRun, vehicle = try vehiclePosition()
        XCTAssertNil(vehicle.progress(for: run, now: trackingNow))
        let valid = try updates()
        XCTAssertEqual(vehicle.progress(for: run, now: trackingNow, updates: valid)?.sequence, 2)
        for snapshot in try [updates(vehicle: "other"), updates(day: "20261028"), updates(status: "CANCELED"),
                             updates(duplicate: true), updates(stopStatus: "SKIPPED"), updates(delay: 900),
                             updates(policy: .explicitZeroUncertainty)] {
            XCTAssertNil(vehicle.progress(for: run, now: trackingNow, updates: snapshot))
        }
        XCTAssertNil(try vehiclePosition(day: "20261028").progress(for: run, now: trackingNow, updates: valid))
        XCTAssertNil(try vehiclePosition(offset: -121).progress(for: run, now: trackingNow, updates: valid))
    }

    func testMarkerUsesProviderCoordinatesOnlyOnTheReportedLeg() throws {
        let run = trackingRun
        var f = feed([run.trip])
        f.stops["B"]!.coordinate = Coordinate(46,11)
        f.stops["C"]!.coordinate = Coordinate(46,11.01)
        let position = try vehiclePosition().progress(for: run, now: trackingNow, updates: updates(), feed: f)
        let fraction = try XCTUnwrap(position?.fraction)
        XCTAssertEqual(fraction, 0.25, accuracy: 0.001)
        let nodes = [RailPoint(32,0), RailPoint(32,100)]
        let marker = TransitRail.marker(nodes: nodes, targetIndex: 1, stopped: false, fraction: fraction)
        XCTAssertEqual(try XCTUnwrap(marker).y, 25, accuracy: 0.1)
        XCTAssertNil(try vehiclePosition(longitude: 12).progress(for: run, now: trackingNow, updates: updates(), feed: f)?.fraction)
        f.shapes[""] = [Coordinate(46,11), Coordinate(46,11.0025), Coordinate(46.005,11.005), Coordinate(46,11.01)]
        let curved = try vehiclePosition().progress(for: run, now: trackingNow, updates: updates(), feed: f)
        XCTAssertLessThan(try XCTUnwrap(curved?.fraction), 0.2)
    }

    func testOriginUsesDepartureAndIntermediateStopKeepsArrival() throws {
        var t = trip("bus", ["A","B","C"], [480,495,500])
        t.times[0].departure += 540
        t.times[1].departure += 60
        let run = try XCTUnwrap(Timetable.occurrences(feed: feed([t]), at: date()).first)
        XCTAssertEqual(run.displayTime(t.times[0]), date(489*60))
        XCTAssertEqual(run.displayTime(t.times[1]), date(495*60))
        let item = StopDeparture(occurrence: run, time: t.times[0])
        XCTAssertEqual(BoardArrival(departure: item, estimate: nil).scheduled, run.departure)
    }
}
