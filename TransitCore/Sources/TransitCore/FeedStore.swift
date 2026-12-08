import Foundation
import CSQLite

/// A fresh SQLite database is populated in a transaction; publication is one atomic rename.
/// Readers never observe a half-imported feed. No dependency on the UI or MapKit.
public enum FeedStore {
    private static let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
    public static func save(_ feed: Feed, to url: URL) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let staging = url.deletingLastPathComponent().appendingPathComponent(UUID().uuidString + ".sqlite")
        defer { try? fm.removeItem(at: staging) }
        var db: OpaquePointer?
        guard sqlite3_open(staging.path, &db) == SQLITE_OK else { throw TransitError.invalid("Impossibile creare il database.") }
        defer { sqlite3_close(db) }
        func execute(_ sql: String) throws {
            guard sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK else { throw TransitError.invalid(String(cString: sqlite3_errmsg(db))) }
        }
        try execute("PRAGMA journal_mode=DELETE; BEGIN IMMEDIATE; CREATE TABLE snapshot (id INTEGER PRIMARY KEY CHECK(id=1), payload BLOB NOT NULL); CREATE TABLE stops (id TEXT PRIMARY KEY, lat REAL, lon REAL, name TEXT); CREATE INDEX stops_location ON stops(lat,lon); CREATE TABLE trips (id TEXT PRIMARY KEY, route_id TEXT, service_id TEXT); CREATE INDEX trips_service ON trips(service_id); CREATE INDEX trips_route ON trips(route_id); CREATE TABLE stop_times (trip_id TEXT, stop_id TEXT, sequence INTEGER, arrival INTEGER, departure INTEGER, PRIMARY KEY(trip_id,sequence)); CREATE INDEX departures ON stop_times(stop_id,departure);")
        let encoder = JSONEncoder(), data = try encoder.encode(feed)
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, "INSERT INTO snapshot VALUES(1,?)", -1, &statement, nil) == SQLITE_OK else { throw TransitError.invalid("Errore schema.") }
        let rc = data.withUnsafeBytes { bytes -> Int32 in
            sqlite3_bind_blob(statement, 1, bytes.baseAddress, Int32(bytes.count), transient)
            return sqlite3_step(statement)
        }
        sqlite3_finalize(statement)
        guard rc == SQLITE_DONE else { throw TransitError.invalid("Errore scrittura dati.") }
        func insert(_ sql: String, rows: [[String]]) throws {
            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { throw TransitError.invalid("Errore indice.") }
            defer { sqlite3_finalize(stmt) }
            for row in rows {
                for (i, value) in row.enumerated() { sqlite3_bind_text(stmt, Int32(i+1), value, -1, transient) }
                guard sqlite3_step(stmt) == SQLITE_DONE else { throw TransitError.invalid("Errore importazione indice.") }
                sqlite3_reset(stmt); sqlite3_clear_bindings(stmt)
            }
        }
        try insert("INSERT INTO stops VALUES(?,?,?,?)", rows: feed.stops.values.map { [$0.id, String($0.coordinate.latitude), String($0.coordinate.longitude), $0.name] })
        try insert("INSERT INTO trips VALUES(?,?,?)", rows: feed.trips.map { [$0.id, $0.routeID, $0.serviceID] })
        try insert("INSERT INTO stop_times VALUES(?,?,?,?,?)", rows: feed.trips.flatMap { trip in trip.times.map { [trip.id, $0.stopID, String($0.sequence), String($0.arrival), String($0.departure)] } })
        try execute("COMMIT; PRAGMA optimize;")
        // POSIX rename replaces atomically on the same volume, including an existing destination.
        guard rename(staging.path, url.path) == 0 else { throw TransitError.invalid("Impossibile pubblicare il database aggiornato.") }
    }
    public static func load(from url: URL) throws -> Feed {
        var db: OpaquePointer?
        guard sqlite3_open_v2(url.path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else {
            sqlite3_close(db); throw TransitError.invalid("Database non disponibile.")
        }
        defer { sqlite3_close(db) }
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, "SELECT payload FROM snapshot WHERE id=1", -1, &stmt, nil) == SQLITE_OK else { throw TransitError.invalid("Database incompatibile.") }
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_step(stmt) == SQLITE_ROW, let bytes = sqlite3_column_blob(stmt, 0) else { throw TransitError.invalid("Database vuoto.") }
        return try JSONDecoder().decode(Feed.self, from: Data(bytes: bytes, count: Int(sqlite3_column_bytes(stmt, 0))))
    }
}
