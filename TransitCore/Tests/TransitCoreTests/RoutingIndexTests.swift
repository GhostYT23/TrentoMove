import XCTest
@testable import TransitCore

extension RoutingTests {
    func testIndexTracksFeedEditsWithoutChangingOriginalSnapshot() throws {
        let f = feed([trip("first", ["A","B"], [481,490]), trip("second", ["B","C"], [493,500])])
        let expected = try search(f)
        XCTAssertEqual(expected.first?.changes, 1)
        var edited = f
        edited.transfers.append(TransferRule(from: "B", to: "B", type: 3, minimum: 0))
        XCTAssertTrue(try search(edited).isEmpty)
        edited.transfers.removeAll()
        edited.trips[1].times[0].pickup = 1
        XCTAssertTrue(try search(edited).isEmpty)
        XCTAssertEqual(try search(f), expected)
        let encoded = try JSONEncoder().encode(f)
        let decoded = try JSONDecoder().decode(Feed.self, from: encoded)
        XCTAssertEqual(try search(decoded), expected)
    }

    func testCachedPathsMatchExhaustiveRadiusAndDirectedRules() throws {
        var f = feed([])
        f.stops["B"]!.coordinate = Coordinate(46.07197, 11.12)
        f.stops["C"]!.coordinate = Coordinate(46.07201, 11.12)
        f.stops["D"]!.coordinate = Coordinate(46.08, 11.12)
        f.transfers = [TransferRule(from: "B", to: "A", type: 3, minimum: 0),
                       TransferRule(from: "D", to: "A", type: 2, minimum: 60)]
        func check(_ feed: Feed) throws {
            let table = feed.routing.index(for: feed)
            let graph = try feed.routing.footpaths(for: feed, table: table)
            let ids = Set(graph.paths.map(\.id))
            for a in feed.stops.values {
                for b in feed.stops.values where a.id != b.id {
                    let rule = feed.transfers.first { $0.from == a.id && $0.to == b.id }
                    let expected = rule.map { $0.type != 3 } ?? (a.coordinate.distance(to: b.coordinate) <= 220)
                    XCTAssertEqual(ids.contains(a.place.id + ">" + b.place.id), expected)
                }
            }
        }
        try check(f)
        f.stops["C"]!.coordinate = Coordinate(46.07, 11.1201)
        try check(f)
    }

    func testFailedTransferDoesNotPoisonNextRequest() async throws {
        var f = feed([trip("one", ["A","B"], [481,490]), trip("two", ["D","C"], [495,500])])
        f.stops["A"]!.coordinate = Coordinate(46.03, 11.12)
        f.stops["C"]!.coordinate = Coordinate(46.11, 11.12)
        let planner = VerifiedJourneyPlanner()
        let from = f.stops["A"]!.place, to = f.stops["C"]!.place
        do {
            _ = try await planner.plan(feed: f, from: from, to: to, request: RoutingRequest(date: date()),
                                       walking: { _, _ in throw TransitError.walkingUnavailable })
            XCTFail("Unverified transfer accepted")
        } catch TransitError.walkingUnavailable {}
        let result = try await planner.plan(feed: f, from: from, to: to, request: RoutingRequest(date: date()),
                                            walking: { a,b in WalkPath(from: a, to: b, seconds: 60, meters: 80) })
        XCTAssertEqual(result.journeys.first?.legs[2].walk?.seconds, 60)
        XCTAssertTrue(result.journeys.allSatisfy(\.verified))
    }

    func testEqualWalkDoesNotDisplaceSameStopTransfer() throws {
        let f = feed([trip("one", ["A","D","B"], [481,486,490]), trip("two", ["B","C"], [493,500])])
        let result = try search(f, transfers: [path("D","B")])
        XCTAssertEqual(result.first?.buses.first?.to.stopID, "B")
        XCTAssertEqual(result.first?.buses.first?.stops.map(\.id), ["A","D","B"])
    }

    func testLaterRoundCanBeatDirectBusByTimeOrWalking() throws {
        let f = feed([trip("direct", ["A","C"], [481,530]), trip("one", ["A","B"], [485,490]),
                      trip("two", ["D","C"], [495,500])])
        let forward = try search(f, transfers: [path("B","D",60)])
        XCTAssertEqual(forward.map(\.walkSeconds), [60,0])
        let reverse = try search(f, at: date(531*60), transfers: [path("B","D",60)], mode: .arrive)
        XCTAssertEqual(reverse.map(\.walkSeconds), [60,0])
        XCTAssertEqual(reverse.first?.departure, date(484*60))
        XCTAssertEqual(reverse.first?.legs[2].departure, date(490*60))
    }

    func testConcurrentQueriesShareOnlyImmutableData() async throws {
        let f = feed([trip("direct", ["A","B","C"], [481,490,505])])
        let a = path("A","A"), e = path("C","C"), start = date()
        try await withThrowingTaskGroup(of: [Journey].self) { group in
            for _ in 0..<24 {
                group.addTask {
                    try TransitRouter(feed: f).route(RoutingRequest(date: start), access: [a], egress: [e], transfers: [])
                }
            }
            for try await results in group { XCTAssertEqual(results.first?.arrival, date(505*60)) }
        }
    }

    func testSharedShapeDoesNotMergeVariantsOrBoardingRules() throws {
        var local = trip("local", ["A","B","C"], [482,490,505])
        var fast = trip("fast", ["A","D","C"], [484,486,495])
        local.shapeID = "shared"
        fast.shapeID = "shared"
        fast.times[0].pickup = 1
        let f = feed([local, fast])
        XCTAssertEqual(try search(f).first?.buses.first?.tripID, "local@20261027")
        XCTAssertEqual(try search(f, from: "D").first?.buses.first?.stops.map(\.id), ["D","C"])
        XCTAssertEqual(try search(f, from: "B").first?.arrival, date(505*60))
    }

    func testMinimumIncludesWalkingAlreadyPerformed() throws {
        var f = feed([trip("first", ["A","B"], [481,490]), trip("next", ["D","C"], [495,505])])
        f.transfers = [TransferRule(from: "B", to: "D", type: 2, minimum: 300)]
        XCTAssertEqual(try search(f, transfers: [path("B","D",120)]).first?.arrival, date(505*60))
        f.transfers[0].minimum = 301
        XCTAssertTrue(try search(f, transfers: [path("B","D",120)]).isEmpty)
    }
}
