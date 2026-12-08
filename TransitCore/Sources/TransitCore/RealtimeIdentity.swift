import Foundation

public struct RealtimeIdentity: Sendable {
    public let tripID: String
    public let routeID: String
    public let stopIDs: [String: String]
    public let sequences: [Int: Int]
}

/// Crosswalk between independently namespaced feeds, based on the complete
/// stop pattern and exact scheduled arrival/departure times, never ID suffixes.
public struct RealtimeIdentityIndex: Sendable {
    private struct Candidate: Sendable {
        var identity: RealtimeIdentity
        var serviceID: String
    }
    private let candidates: [String: [Candidate]]
    private let services: [Service]
    private let exceptions: [ServiceException]
    public init(directory: URL, local: Feed) throws {
        func table(_ name: String, optional: Bool = false) throws -> [[String: String]] {
            let path = directory.appendingPathComponent(name + ".txt")
            if optional && !FileManager.default.fileExists(atPath: path.path) { return [] }
            return try CSV.rows(String(contentsOf: path, encoding: .utf8))
        }
        let agencies = try table("agency")
        guard !agencies.isEmpty, agencies.allSatisfy({ $0["agency_timezone"] == "Europe/Rome" }) else { throw TransitError.invalid("Fuso del catalogo realtime non riconosciuto.") }
        let weekdays = ["sunday","monday","tuesday","wednesday","thursday","friday","saturday"]
        services = try table("calendar", optional: true).compactMap { row in
            guard let id = row["service_id"], let start = row["start_date"], let end = row["end_date"],
                  local.clock.day(start) != nil, local.clock.day(end) != nil, weekdays.allSatisfy({ ["0","1"].contains(row[$0] ?? "") }) else { return nil }
            return Service(id: id, start: start, end: end, weekdays: weekdays.map { row[$0] == "1" })
        }
        exceptions = try table("calendar_dates", optional: true).compactMap { row in
            guard let id = row["service_id"], let date = row["date"], local.clock.day(date) != nil,
                  let type = row["exception_type"], ["1","2"].contains(type) else { return nil }
            return ServiceException(serviceID: id, date: date, added: type == "1")
        }
        // Exact public stop code/name plus proximity: opposite palinas are never merged.
        func name(_ s: String) -> String { s.folding(options: [.caseInsensitive,.diacriticInsensitive], locale: Locale(identifier: "it_IT")).trimmingCharacters(in: .whitespacesAndNewlines) }
        var stops = [String: String]()
        for row in try table("stops") {
            guard let id = row["stop_id"], let lat = Double(row["stop_lat"] ?? ""), let lon = Double(row["stop_lon"] ?? "") else { continue }
            let nearby = local.stops.values.filter { $0.coordinate.distance(to: Coordinate(lat,lon)) < 20 }
            let exactCodes = nearby.filter { !(row["stop_code"] ?? "").isEmpty && row["stop_code"] == $0.code }
            let matches = exactCodes.isEmpty ? nearby.filter { name(row["stop_name"] ?? "") == name($0.name) } : exactCodes
            if matches.count == 1 { stops[id] = matches[0].id }
        }
        let localNames = Set(local.routes.values.map(\.shortName))
        var routes = [String: String]()
        for row in try table("routes") {
            if let id = row["route_id"], let short = row["route_short_name"], localNames.contains(short), row["route_type"] == "3" { routes[id] = short }
        }
        let trips = try table("trips").filter { routes[$0["route_id"] ?? ""] != nil }
        let ids = Set(trips.compactMap { $0["trip_id"] })
        var times = [String: [StopTime]](), bad = Set<String>()
        try CSV.scan(file: directory.appendingPathComponent("stop_times.txt")) { row in
            guard let id = row["trip_id"], ids.contains(id), !bad.contains(id) else { return }
            guard let stopID = row["stop_id"], stops[stopID] != nil,
                  let seq = Int(row["stop_sequence"] ?? ""), let arrival = ServiceClock.seconds(row["arrival_time"] ?? ""),
                  let departure = ServiceClock.seconds(row["departure_time"] ?? ""), arrival <= departure else { bad.insert(id); times[id] = nil; return }
            times[id, default: []].append(StopTime(stopID: stopID, sequence: seq, arrival: arrival, departure: departure,
                                                 pickup: Int(row["pickup_type"] ?? "0") ?? 0, dropOff: Int(row["drop_off_type"] ?? "0") ?? 0))
        }
        func signature(_ route: String, _ times: [StopTime], _ mapping: [String: String]? = nil) -> String {
            route + "|" + times.map { "\(mapping?[$0.stopID] ?? $0.stopID):\($0.arrival):\($0.departure):\($0.pickup):\($0.dropOff)" }.joined(separator: "|")
        }
        let localByPattern = Dictionary(grouping: local.trips) { signature(local.routes[$0.routeID]?.shortName ?? "", $0.times) }
        var built = [String: [Candidate]]()
        for row in trips {
            guard let id = row["trip_id"], !bad.contains(id), let routeID = row["route_id"], let short = routes[routeID], let serviceID = row["service_id"], let values = times[id] else { continue }
            let sorted = values.sorted { $0.sequence < $1.sequence }
            guard sorted.count >= 2, Set(sorted.map(\.sequence)).count == sorted.count,
                  let matches = localByPattern[signature(short,sorted,stops)] else { continue }
            for match in matches {
                var stopIDs = [String: String](), sequences = [Int: Int](), consistent = true
                for (localTime,remoteTime) in zip(match.times,sorted) {
                    if let previous = stopIDs[localTime.stopID], previous != remoteTime.stopID { consistent = false }
                    stopIDs[localTime.stopID] = remoteTime.stopID; sequences[localTime.sequence] = remoteTime.sequence
                }
                if consistent { built[match.id, default: []].append(Candidate(identity: RealtimeIdentity(tripID: id, routeID: routeID, stopIDs: stopIDs, sequences: sequences), serviceID: serviceID)) }
            }
        }
        candidates = built
    }
    public func identity(for run: TripOccurrence) -> RealtimeIdentity? {
        let clock = ServiceClock(timezone: "Europe/Rome")
        guard let day = clock.day(run.serviceDate) else { return nil }
        let weekday = clock.calendar.component(.weekday, from: day)-1
        var active = Set(services.filter { run.serviceDate >= $0.start && run.serviceDate <= $0.end && $0.weekdays[weekday] }.map(\.id))
        for exception in exceptions where exception.date == run.serviceDate {
            if exception.added { active.insert(exception.serviceID) } else { active.remove(exception.serviceID) }
        }
        let matches = (candidates[run.trip.id] ?? []).filter { active.contains($0.serviceID) }
        return matches.count == 1 ? matches[0].identity : nil
    }
}

extension CSV {
    /// Streaming import avoids materializing a regional stop_times table in RAM.
    public static func scan(file: URL, consume: ([String: String]) throws -> Void) throws {
        let handle = try FileHandle(forReadingFrom: file); defer { try? handle.close() }
        var header: [String]?, row = [String](), field = [UInt8](), quoted = false, closed = false, skipLF = false
        func finishField() { row.append(String(decoding: field, as: UTF8.self)); field.removeAll(keepingCapacity: true); closed = false }
        func finishRow() throws {
            finishField()
            defer { row.removeAll(keepingCapacity: true) }
            guard row.contains(where: { !$0.isEmpty }) else { return }
            if let header {
                guard header.count == row.count else { throw TransitError.invalid("Catalogo realtime: CSV incoerente.") }
                try consume(Dictionary(uniqueKeysWithValues: zip(header,row)))
            } else {
                row[0] = row[0].replacingOccurrences(of: "\u{FEFF}", with: "")
                guard Set(row).count == row.count else { throw TransitError.invalid("Catalogo realtime: colonne duplicate.") }
                header = row
            }
        }
        while let data = try handle.read(upToCount: 65536), !data.isEmpty {
            for b in data {
                if skipLF { skipLF = false; if b == 10 { continue } }
                if quoted {
                    if b == 34 { quoted = false; closed = true } else { field.append(b) }
                } else if closed && b == 34 { quoted = true; closed = false; field.append(b) }
                else if b == 44 { finishField() }
                else if b == 10 || b == 13 { try finishRow(); skipLF = b == 13 }
                else if b == 34 && field.isEmpty && !closed { quoted = true }
                else { guard !closed else { throw TransitError.invalid("Catalogo realtime: CSV non valido.") }; field.append(b) }
            }
        }
        guard !quoted else { throw TransitError.invalid("Catalogo realtime troncato.") }
        if !field.isEmpty || !row.isEmpty || closed { try finishRow() }
    }
}
