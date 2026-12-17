import Foundation

public struct Coordinate: Codable, Hashable, Sendable {
    public var latitude: Double
    public var longitude: Double
    public init(_ latitude: Double, _ longitude: Double) { self.latitude = latitude; self.longitude = longitude }
    public func distance(to other: Coordinate) -> Double {
        let rad = Double.pi / 180, a = latitude * rad, b = other.latitude * rad
        let h = pow(sin((b-a)/2), 2) + cos(a)*cos(b)*pow(sin((other.longitude-longitude)*rad/2), 2)
        return 6_371_000 * 2 * atan2(sqrt(h), sqrt(max(0, 1-h)))
    }
}
public struct Place: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var name: String
    public var coordinate: Coordinate
    public var stopID: String?
    public init(id: String = UUID().uuidString, name: String, coordinate: Coordinate, stopID: String? = nil) {
        self.id = id; self.name = name; self.coordinate = coordinate; self.stopID = stopID
    }
}
public struct Stop: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var code: String
    public var name: String
    public var coordinate: Coordinate
    public var wheelchair: Int
    public var place: Place { Place(id: "stop:"+id, name: name, coordinate: coordinate, stopID: id) }
}
public struct Route: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var shortName: String
    public var longName: String
    public var color: String
}
public struct StopTime: Codable, Hashable, Sendable {
    public var stopID: String
    public var sequence: Int
    public var arrival: Int
    public var departure: Int
    public var pickup: Int
    public var dropOff: Int
}
public struct Trip: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var routeID: String
    public var serviceID: String
    public var headsign: String
    public var direction: String
    public var shapeID: String
    public var times: [StopTime]
}
public struct Service: Codable, Hashable, Sendable {
    public var id: String
    public var start: String
    public var end: String
    /// Sunday first, matching Foundation weekday.
    public var weekdays: [Bool]
}
public struct ServiceException: Codable, Hashable, Sendable {
    public var serviceID: String
    public var date: String
    public var added: Bool
}
public struct TransferRule: Codable, Hashable, Sendable {
    public var from: String
    public var to: String
    public var type: Int
    public var minimum: Int
}
public struct Feed: Codable, Sendable {
    public var version: String
    public var timezone: String
    public var start: String
    public var end: String
    public var importedAt: Date
    public var stops: [String: Stop] { didSet { routing = RoutingCache() } }
    public var routes: [String: Route] { didSet { routing = RoutingCache() } }
    public var trips: [Trip] { didSet { routing = RoutingCache() } }
    public var services: [Service]
    public var exceptions: [ServiceException]
    public var transfers: [TransferRule] { didSet { routing = RoutingCache() } }
    public var shapes: [String: [Coordinate]]
    public var warnings: [String]

    // Derived data stays out of the SQLite/JSON snapshot.
    var routing = RoutingCache()
    private enum CodingKeys: String, CodingKey {
        case version, timezone, start, end, importedAt, stops, routes, trips
        case services, exceptions, transfers, shapes, warnings
    }
    public var clock: ServiceClock { ServiceClock(timezone: timezone) }
    public func covers(_ date: Date) -> Bool { let key = clock.key(date); return key >= start && key <= end }
}
public enum TransitError: LocalizedError {
    case invalid(String), outsideCoverage, noRoute, walkingUnavailable, searchLimit
    public var errorDescription: String? {
        switch self {
        case .invalid(let message): return message
        case .outsideCoverage: return "La data non è coperta dagli orari disponibili. Aggiorna i dati o scegli un'altra data."
        case .noRoute: return "Nessun percorso trovato con questi limiti. Prova un altro orario o aumenta la camminata."
        case .walkingUnavailable: return "Non riesco a verificare il percorso a piedi. Scegli le fermate esatte o riprova con una connessione."
        case .searchLimit: return "Verifica dei trasferimenti incompleta. Prova a cercare tra fermate precise."
        }
    }
}
public struct WalkPath: Codable, Hashable, Sendable {
    public var from: Place
    public var to: Place
    public var seconds: Int
    public var meters: Double
    public var points: [Coordinate]
    public var verified: Bool
    public var id: String { from.id + ">" + to.id }
    public init(from: Place, to: Place, seconds: Int, meters: Double, points: [Coordinate] = [], verified: Bool = true) {
        self.from = from; self.to = to; self.seconds = seconds; self.meters = meters
        self.points = points; self.verified = verified
    }
}
public struct Leg: Codable, Hashable, Identifiable, Sendable {
    public enum Kind: String, Codable, Sendable { case walking, bus }
    public var kind: Kind
    public var from: Place
    public var to: Place
    public var departure: Date
    public var arrival: Date
    public var tripID: String?
    public var route: Route?
    public var headsign: String?
    public var stops: [Stop]
    public var walk: WalkPath?
    public var points: [Coordinate]
    public var id: String { "\(kind.rawValue):\(tripID ?? ""): \(from.id):\(to.id):\(departure.timeIntervalSince1970)" }
    public static func walking(_ path: WalkPath, at date: Date) -> Leg {
        Leg(kind: .walking, from: path.from, to: path.to, departure: date,
            arrival: date.addingTimeInterval(Double(path.seconds)), stops: [], walk: path, points: path.points)
    }
}
public struct Journey: Codable, Hashable, Identifiable, Sendable {
    public var legs: [Leg]
    public var id: String { legs.map(\.id).joined(separator: "|") }
    public var departure: Date { legs.first!.departure }
    public var arrival: Date { legs.last!.arrival }
    public var duration: TimeInterval { arrival.timeIntervalSince(departure) }
    public var buses: [Leg] { legs.filter { $0.kind == .bus } }
    public var changes: Int { max(0, buses.count-1) }
    public var walkSeconds: Int { legs.reduce(0) { $0 + ($1.walk?.seconds ?? 0) } }
    public var walkMeters: Double { legs.reduce(0) { $0 + ($1.walk?.meters ?? 0) } }
    public var verified: Bool { legs.allSatisfy { $0.walk?.verified != false } }
}
public enum SearchMode: String, CaseIterable, Sendable { case now = "Adesso", depart = "Parti alle", arrive = "Arriva entro", last = "Ultime corse" }
public struct RoutingRequest: Sendable {
    public var date: Date
    public var mode: SearchMode
    public var maxChanges: Int
    public var maxWalkSeconds: Int
    public var transferBuffer: Int
    public var boardingBuffer: Int
    public init(date: Date, mode: SearchMode = .depart, maxChanges: Int = 2, maxWalkSeconds: Int = 900,
                transferBuffer: Int = 120, boardingBuffer: Int = 60) {
        self.date = date; self.mode = mode; self.maxChanges = maxChanges; self.maxWalkSeconds = maxWalkSeconds
        self.transferBuffer = transferBuffer; self.boardingBuffer = boardingBuffer
    }
}
public protocol TransitRealtimeProvider: Sendable {
    func updates(for tripIDs: [String]) async throws -> [TripUpdate]
}
public struct TripUpdate: Sendable {
    public var tripID: String
    public var serviceDate: String
    public var observedAt: Date
    public var delaysBySequence: [Int: Int]
    public var cancelled: Bool
}
/// Honest static fallback. No inferred GPS positions or fake zero delays.
public struct NullRealtimeProvider: TransitRealtimeProvider {
    public init() {}
    public func updates(for tripIDs: [String]) async throws -> [TripUpdate] { [] }
}
