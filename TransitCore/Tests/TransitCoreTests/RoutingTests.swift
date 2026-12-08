import XCTest
@testable import TransitCore

final class RoutingTests: XCTestCase {
    let clock = ServiceClock(timezone: "Europe/Rome")
    func date(_ time: Int = 8*3600, day: String = "20261027") -> Date { clock.anchor(clock.day(day)!).addingTimeInterval(Double(time)) }
    func stop(_ id: String) -> Stop { Stop(id: id, code: id, name: id, coordinate: Coordinate(46.07, 11.12), wheelchair: 0) }
    func trip(_ id: String, _ stops: [String], _ minutes: [Int], service: String = "daily") -> Trip {
        Trip(id: id, routeID: "R", serviceID: service, headsign: stops.last!, direction: "0", shapeID: "", times: zip(stops, minutes).enumerated().map {
            StopTime(stopID: $0.element.0, sequence: $0.offset, arrival: $0.element.1*60, departure: $0.element.1*60, pickup: 0, dropOff: 0)
        })
    }
    func feed(_ trips: [Trip]) -> Feed {
        Feed(version: "test", timezone: "Europe/Rome", start: "20260101", end: "20261231", importedAt: Date(),
             stops: Dictionary(uniqueKeysWithValues: ["A","B","C","D"].map { ($0, stop($0)) }),
             routes: ["R": Route(id: "R", shortName: "5", longName: "Test", color: "000000")], trips: trips,
             services: [Service(id: "daily", start: "20260101", end: "20261231", weekdays: Array(repeating: true, count: 7))],
             exceptions: [], transfers: [], shapes: [:], warnings: [])
    }
    func path(_ from: String, _ to: String, _ seconds: Int = 0) -> WalkPath {
        WalkPath(from: stop(from).place, to: stop(to).place, seconds: seconds, meters: Double(seconds))
    }
    func search(_ feed: Feed, from: String = "A", to: String = "C", at: Date? = nil, transfers: [WalkPath] = [], mode: SearchMode = .depart) throws -> [Journey] {
        try TransitRouter(feed: feed).route(RoutingRequest(date: at ?? date(), mode: mode), access: [path(from, from)], egress: [path(to, to)], transfers: transfers)
    }
    func testDirect() throws {
        let result = try search(feed([trip("one", ["A","B","C"], [481,490,500])]))
        XCTAssertEqual(result.first?.changes, 0); XCTAssertEqual(result.first?.arrival, date(500*60))
    }
    func testWrongDirection() throws { XCTAssertTrue(try search(feed([trip("one", ["C","B","A"], [481,490,500])])).isEmpty) }
    func testTransfer() throws {
        let result = try search(feed([trip("one", ["A","B"], [481,490]), trip("two", ["B","C"], [493,500])]))
        XCTAssertEqual(result.first?.changes, 1)
    }
    func testImpossibleConnection() throws {
        XCTAssertTrue(try search(feed([trip("one", ["A","B"], [481,490]), trip("two", ["B","C"], [491,500])])).isEmpty)
    }
    func testWalkingTransferAndBuffer() throws {
        let f = feed([trip("one", ["A","B"], [481,490]), trip("two", ["D","C"], [494,500])])
        XCTAssertTrue(try search(f, transfers: [path("B","D",180)]).isEmpty)
        XCTAssertFalse(try search(f, transfers: [path("B","D",60)]).isEmpty)
    }
    func testForbiddenTransfer() throws {
        var f = feed([trip("one", ["A","B"], [481,490]), trip("two", ["B","C"], [494,500])])
        f.transfers = [TransferRule(from: "B", to: "B", type: 3, minimum: 0)]
        XCTAssertTrue(try search(f).isEmpty)
    }
    func testMinimumTransferTime() throws {
        var f = feed([trip("one", ["A","B"], [481,490]), trip("two", ["B","C"], [494,500])])
        f.transfers = [TransferRule(from: "B", to: "B", type: 2, minimum: 300)]
        XCTAssertTrue(try search(f).isEmpty)
    }
    func testSundayAndException() throws {
        var f = feed([trip("one", ["A","C"], [481,500])]); f.services[0].weekdays[0] = false
        XCTAssertTrue(try search(f, at: date(day: "20261025")).isEmpty)
        f.exceptions = [ServiceException(serviceID: "daily", date: "20261025", added: true)]
        XCTAssertFalse(try search(f, at: date(day: "20261025")).isEmpty)
    }
    func testRemovedService() throws {
        var f = feed([trip("one", ["A","C"], [481,500])]); f.exceptions = [ServiceException(serviceID: "daily", date: "20261027", added: false), ServiceException(serviceID: "daily", date: "20261028", added: false)]
        XCTAssertTrue(try search(f).isEmpty)
    }
    func testAfterMidnightPreviousServiceDay() throws {
        var f = feed([trip("night", ["A","C"], [1450,1470])]); f.services[0].weekdays = Array(repeating: false, count: 7)
        f.exceptions = [ServiceException(serviceID: "daily", date: "20261026", added: true)]
        let result = try search(f, at: date(5*60))
        XCTAssertEqual(result.first?.arrival, date(30*60))
    }
    func testDSTAnchors() {
        let spring = clock.day("20260329")!, autumn = clock.day("20261025")!
        XCTAssertEqual(clock.calendar.component(.hour, from: clock.anchor(spring).addingTimeInterval(8*3600)), 8)
        XCTAssertEqual(clock.calendar.component(.hour, from: clock.anchor(autumn).addingTimeInterval(8*3600)), 8)
        XCTAssertEqual(ServiceClock.seconds("25:10:00"), 90600)
        XCTAssertNil(ServiceClock.seconds("12:67:00"))
    }
    func testVariants() throws {
        XCTAssertTrue(try search(feed([trip("a", ["A","B"], [481,490]), trip("b", ["D","C"], [491,500])])).isEmpty)
    }
    func testArriveBySelectsLatestDeparture() throws {
        let f = feed([trip("a", ["A","C"], [481,490]), trip("b", ["A","C"], [490,500])])
        let result = try search(f, at: date(501*60), mode: .arrive)
        XCTAssertEqual(result.first?.buses.first?.tripID, "b@20261027")
        XCTAssertEqual(result.first?.departure, date(489*60))
    }
    func testExpiredFeed() throws {
        XCTAssertThrowsError(try search(feed([]), at: date(day: "20270101")))
    }
    func testFartherStopWins() throws {
        let f = feed([trip("a", ["A","C"], [481,530]), trip("b", ["B","C"], [490,500])])
        let result = try TransitRouter(feed: f).route(RoutingRequest(date: date()), access: [path("A","A"),path("A","B",300)], egress: [path("C","C")], transfers: [])
        XCTAssertEqual(result.first?.buses.first?.tripID, "b@20261027")
    }
    func testNoPickupOrDropOff() throws {
        var t = trip("one", ["A","C"], [481,500]); t.times[0].pickup = 1
        XCTAssertTrue(try search(feed([t])).isEmpty)
        t.times[0].pickup = 0; t.times[1].dropOff = 1
        XCTAssertTrue(try search(feed([t])).isEmpty)
    }
    func testWalkingOnlyAndLimit() throws {
        let f = feed([]), direct = path("A","C",540)
        let result = try TransitRouter(feed: f).route(RoutingRequest(date: date()), access: [], egress: [], transfers: [], direct: direct)
        XCTAssertEqual(result.first?.buses.count, 0)
        XCTAssertTrue(try TransitRouter(feed: f).route(RoutingRequest(date: date(), maxWalkSeconds: 300), access: [], egress: [], transfers: [], direct: direct).isEmpty)
    }
    func testCSVQuotedAndMultiline() throws {
        let result = try CSV.rows("\u{FEFF}id,name\r\n1,\"Piazza, Dante\"\r\n2,\"Via \"\"Roma\"\"\nTrento\"\r\n")
        XCTAssertEqual(result[0]["name"], "Piazza, Dante"); XCTAssertEqual(result[1]["name"], "Via \"Roma\"\nTrento")
        XCTAssertThrowsError(try CSV.rows("a,b\n1,\"oops"))
    }
    func testOfficialCSVLiteralQuotesAndBOM() throws {
        let actual = "\u{FEFF}id,name\r\n1,Gardolo \"Materna Paludi\"\r\n"
        XCTAssertEqual(try CSV.rows(actual)[0]["name"], "Gardolo \"Materna Paludi\"")
    }
    func testTwoChangesAndLimit() throws {
        let f = feed([trip("a", ["A","B"], [481,490]), trip("b", ["B","D"], [493,500]), trip("c", ["D","C"], [503,510])])
        XCTAssertEqual(try search(f).first?.changes, 2)
        let result = try TransitRouter(feed: f).route(RoutingRequest(date: date(), maxChanges: 1), access: [path("A","A")], egress: [path("C","C")], transfers: [])
        XCTAssertTrue(result.isEmpty)
    }
    func testOvertakingTrip() throws {
        let f = feed([trip("slow", ["A","C"], [481,520]), trip("fast", ["A","C"], [485,500])])
        XCTAssertEqual(try search(f).first?.buses.first?.tripID, "fast@20261027")
    }
    func testSQLiteRoundtripAndReplacement() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+".sqlite")
        defer { try? FileManager.default.removeItem(at: url) }
        try FeedStore.save(feed([trip("a", ["A","C"], [481,500])]), to: url)
        XCTAssertEqual(try FeedStore.load(from: url).trips.first?.id, "a")
        try FeedStore.save(feed([trip("b", ["A","C"], [481,500])]), to: url)
        XCTAssertEqual(try FeedStore.load(from: url).trips.first?.id, "b")
    }
    func testNullRealtime() async throws {
        let values = try await NullRealtimeProvider().updates(for: ["one"])
        XCTAssertTrue(values.isEmpty)
    }
    func testRealFeedWhenProvided() throws {
        guard let path = ProcessInfo.processInfo.environment["TRENTO_GTFS_DIR"] else { throw XCTSkip("Set TRENTO_GTFS_DIR for integration test") }
        let f = try GTFSImporter.load(directory: URL(fileURLWithPath: path))
        XCTAssertEqual(f.routes.count, 25); XCTAssertNil(f.routes["531"]); XCTAssertNil(f.routes["512"])
        XCTAssertFalse(f.trips.isEmpty); XCTAssertTrue(f.warnings.isEmpty, f.warnings.joined(separator: ", "))
        let a = f.stops.values.first { $0.name.contains("Piazza Dante") }
        let b = f.stops.values.first { ($0.name.contains("Povo") && $0.name.contains("Polo Scientifico")) }
        XCTAssertNotNil(a); XCTAssertNotNil(b)
        if let a, let b {
            let paths = f.stops.values.filter { $0.name.contains("Piazza Dante") }.map { WalkPath(from: a.place, to: $0.place, seconds: 120, meters: 100) }
            let ends = f.stops.values.filter { ($0.name.contains("Povo") && $0.name.contains("Polo Scientifico")) }.map { WalkPath(from: $0.place, to: b.place, seconds: 120, meters: 100) }
            let result = try TransitRouter(feed: f).route(RoutingRequest(date: date()), access: paths, egress: ends, transfers: [])
            XCTAssertFalse(result.isEmpty); print("Real feed:", f.routes.count, "routes", f.stops.count, "stops", f.trips.count, "trips; journey", result.first?.duration ?? -1)
        }
    }
}
