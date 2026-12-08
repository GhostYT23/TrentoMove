import XCTest
@testable import TransitCore

extension RoutingTests {
    func testSameNameStopsKeepOppositeDirections() {
        var inbound = trip("in", ["A","C"], [485,500]); inbound.headsign = "Piazza Dante"
        var outbound = trip("out", ["B","D"], [485,500]); outbound.headsign = "Povo"
        // Both trip direction_id values are deliberately 0: they are not geographic bearings.
        var f = feed([inbound,outbound]); f.stops["A"]!.name = "Ponte Lodovico"; f.stops["B"]!.name = "Ponte Lodovico"
        let index = StopDirectionIndex(feed: f)
        XCTAssertEqual(index.directions(at: "A").map(\.headsign), ["Piazza Dante"])
        XCTAssertEqual(index.directions(at: "B").map(\.headsign), ["Povo"])
        XCTAssertEqual(index.directions(at: "A").first?.nextStop.id, "C")
        XCTAssertNotEqual(index.summary(at: "A"), index.summary(at: "B"))
    }
    func testSamePalinaCanHaveDifferentNextStops() {
        var a = trip("a", ["A","B","C"], [485,490,500]); a.headsign = "Centro"
        var b = trip("b", ["A","D","C"], [486,491,501]); b.headsign = "Centro"
        let options = StopDirectionIndex(feed: feed([a,b])).directions(at: "A")
        XCTAssertEqual(options.count, 2)
        XCTAssertEqual(Set(options.map { $0.nextStop.id }), Set(["B","D"]))
    }
    func testTerminalAndNoPickupDoNotAdvertiseBoardingDirection() {
        var a = trip("a", ["A","C"], [485,500]); a.times[0].pickup = 1
        let index = StopDirectionIndex(feed: feed([a]))
        XCTAssertTrue(index.directions(at: "A").isEmpty)
        XCTAssertTrue(index.directions(at: "C").isEmpty)
    }
    func testNearbyCandidatesIncludeMoreThanEightAndRespectRadius() {
        var f = feed([]); f.stops = [:]
        for n in 0..<12 {
            var s = stop(String(n)); s.coordinate = Coordinate(46.07 + Double(n)*0.0002, 11.12)
            f.stops[s.id] = s
        }
        var far = stop("far"); far.coordinate = Coordinate(47,12); f.stops[far.id] = far
        let origin = Place(name: "GPS", coordinate: Coordinate(46.07,11.12))
        let nearby = CandidateStops.nearby(in: f, place: origin)
        XCTAssertEqual(nearby.count, 12); XCTAssertFalse(nearby.contains { $0.id == "far" })
        XCTAssertEqual(nearby.first?.id, "0")
    }
    func testExplicitStopDoesNotMergeOppositePalinas() {
        var f = feed([]); f.stops["A"]!.name = "Ponte Lodovico"; f.stops["B"]!.name = "Ponte Lodovico"
        XCTAssertEqual(CandidateStops.nearby(in: f, place: f.stops["B"]!.place).map(\.id), ["B"])
    }
    func testAdviceUsesWinningBoardingPointAndAccessTime() throws {
        let f = feed([trip("a", ["B","C"], [485,500])])
        let result = try TransitRouter(feed: f).route(RoutingRequest(date: date()), access: [path("A","B",120)], egress: [path("C","C")], transfers: [])
        let advice = try XCTUnwrap(result.first.flatMap { BoardingAdvice(journey: $0) })
        XCTAssertEqual(advice.stop.id, "B"); XCTAssertEqual(advice.walkingSeconds, 120)
        XCTAssertEqual(advice.waitingSeconds, 180); XCTAssertEqual(advice.nextStop?.id, "C")
    }
    func testAdviceDoesNotInventBusForWalkingJourney() throws {
        let results = try TransitRouter(feed: feed([])).route(RoutingRequest(date: date()), access: [], egress: [], transfers: [], direct: path("A","C",120))
        XCTAssertNil(BoardingAdvice(journey: try XCTUnwrap(results.first)))
    }
    func testVerifiedPlannerRechecksWinnerAfterRealWalkMakesBusUnreachable() async throws {
        let f = feed([trip("a", ["A","C"], [485,510]),trip("b", ["B","C"], [486,500])])
        let origin = Place(id: "gps", name: "GPS", coordinate: Coordinate(46.07,11.12))
        let destination = Place(id: "destination", name: "Destination", coordinate: Coordinate(46.07,11.12))
        let result = try await VerifiedJourneyPlanner().plan(feed: f, from: origin, to: destination, request: RoutingRequest(date: date()), walking: { a,b in
            let seconds: Int
            if a.id == "gps", b.id == "destination" { seconds = 3600 }
            else if a.id == "gps", b.stopID == "B" { seconds = 500 }
            else if a.id == "gps" { seconds = 60 }
            else { seconds = 0 }
            return WalkPath(from: a, to: b, seconds: seconds, meters: Double(seconds))
        })
        XCTAssertEqual(result.journeys.first?.buses.first?.from.stopID, "A")
        XCTAssertTrue(result.journeys.allSatisfy(\.verified)); XCTAssertEqual(result.candidateStopCount, 4)
    }
    func testVerifiedPlannerRejectsUnverifiedWalkingProvider() async {
        let f = feed([trip("a", ["A","C"], [485,500])])
        do {
            _ = try await VerifiedJourneyPlanner().plan(feed: f,
                from: Place(id: "gps", name: "GPS", coordinate: Coordinate(46.07,11.12)),
                to: Place(id: "target", name: "Target", coordinate: Coordinate(46.07,11.12)),
                request: RoutingRequest(date: date()), walking: { a,b in WalkPath(from: a, to: b, seconds: 0, meters: 0, verified: false) })
            XCTFail("Unverified walking paths must never become a displayed recommendation")
        } catch { XCTAssertTrue(error is TransitError) }
    }
    func testRealPonteLodovicoBoardingDirections() throws {
        guard let path = ProcessInfo.processInfo.environment["TRENTO_GTFS_DIR"] else { throw XCTSkip("Set TRENTO_GTFS_DIR") }
        let f = try GTFSImporter.load(directory: URL(fileURLWithPath: path))
        let index = StopDirectionIndex(feed: f)
        XCTAssertEqual(f.stops["174"]?.name, "Ponte Lodovico")
        XCTAssertEqual(f.stops["175"]?.name, "Ponte Lodovico")
        XCTAssertTrue(index.directions(at: "174").contains { $0.route.shortName == "5" && $0.headsign == "Oltrecastello" && $0.nextStop.name.contains("Mesiano") })
        XCTAssertTrue(index.directions(at: "175").contains { $0.route.shortName == "5" && $0.headsign.contains("Piazza Dante") && $0.nextStop.name.contains("Venezia") })
        // Same palina also hosts a different line that next calls at San Donà.
        XCTAssertTrue(index.directions(at: "175").contains { $0.route.shortName == "16" && $0.nextStop.name == "San Donà" })
    }
}
