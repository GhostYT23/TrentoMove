import Foundation

public enum CSV {
    /// RFC 4180-style CSV: quoted commas/newlines, escaped quotes, BOM, CRLF.
    public static func rows(_ text: String) throws -> [[String: String]] {
        let normalized = text.hasPrefix("\u{FEFF}") ? String(text.dropFirst()) : text
        let bytes = Array(normalized.utf8), comma: UInt8 = 44, quote: UInt8 = 34
        var records = [[String]](), row = [String](), field = [UInt8](), quoted = false, closed = false, i = 0
        func finishField() { row.append(String(decoding: field, as: UTF8.self)); field.removeAll(keepingCapacity: true); closed = false }
        func finishRow() { finishField(); if row.contains(where: { !$0.isEmpty }) { records.append(row) }; row.removeAll(keepingCapacity: true) }
        while i < bytes.count {
            let b = bytes[i]
            if quoted {
                if b == quote {
                    if i+1 < bytes.count && bytes[i+1] == quote { field.append(quote); i += 1 }
                    else { quoted = false; closed = true }
                } else { field.append(b) }
            } else if b == quote {
                guard !closed else { throw TransitError.invalid("CSV: virgolette non valide.") }
                // The official TT feed includes literal quotes in unquoted names.
                if field.isEmpty { quoted = true } else { field.append(quote) }
            } else if b == comma { finishField() }
            else if b == 10 || b == 13 {
                finishRow()
                if b == 13 && i+1 < bytes.count && bytes[i+1] == 10 { i += 1 }
            } else {
                guard !closed else { throw TransitError.invalid("CSV: caratteri dopo una stringa chiusa.") }
                field.append(b)
            }
            i += 1
        }
        guard !quoted else { throw TransitError.invalid("CSV troncato.") }
        if !field.isEmpty || !row.isEmpty || closed { finishRow() }
        guard var headers = records.first else { return [] }
        headers[0] = headers[0].replacingOccurrences(of: "\u{FEFF}", with: "")
        guard Set(headers).count == headers.count else { throw TransitError.invalid("CSV: colonne duplicate.") }
        return try records.dropFirst().map { values in
            guard values.count == headers.count else { throw TransitError.invalid("CSV: numero di colonne incoerente.") }
            return Dictionary(uniqueKeysWithValues: zip(headers, values))
        }
    }
}
public struct ServiceClock: Sendable {
    public var calendar: Calendar
    public init(timezone: String) {
        var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: timezone) ?? TimeZone(secondsFromGMT: 0)!
        calendar = c
    }
    public func key(_ date: Date) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d%02d%02d", c.year!, c.month!, c.day!)
    }
    public func day(_ key: String) -> Date? {
        guard key.count == 8, let n = Int(key) else { return nil }
        let y = n/10000, m = n/100 % 100, d = n % 100
        guard let result = calendar.date(from: DateComponents(year: y, month: m, day: d, hour: 12)), self.key(result) == key else { return nil }
        return result
    }
    /// GTFS times count elapsed seconds from local noon minus 12 hours (DST-safe).
    public func anchor(_ date: Date) -> Date {
        let noon = calendar.date(bySettingHour: 12, minute: 0, second: 0, of: date)!
        return noon.addingTimeInterval(-43_200)
    }
    public func shifted(_ date: Date, days: Int) -> Date { calendar.date(byAdding: .day, value: days, to: date)! }
    public func activeServices(in feed: Feed, on date: Date) -> Set<String> {
        let k = key(date), weekday = calendar.component(.weekday, from: date)-1
        var active = Set(feed.services.filter { k >= $0.start && k <= $0.end && $0.weekdays[weekday] }.map(\.id))
        for exception in feed.exceptions where exception.date == k {
            if exception.added { active.insert(exception.serviceID) } else { active.remove(exception.serviceID) }
        }
        return active
    }
    public static func seconds(_ value: String) -> Int? {
        let p = value.split(separator: ":", omittingEmptySubsequences: false)
        guard p.count == 3, let h = Int(p[0]), let m = Int(p[1]), let s = Int(p[2]),
              h >= 0, h <= 167, (0..<60).contains(m), (0..<60).contains(s) else { return nil }
        return h*3600 + m*60 + s
    }
}
public enum GTFSImporter {
    /// Verified against the official Urbano Trento line catalogue, 27 October 2026.
    /// Intracomunale Lavis L1-L4 is a separate network. Line 17 remains included.
    public static let trentoRoutes: [String: String] = [
        "536":"1", "538":"2", "396":"3", "539":"4", "400":"5", "535":"5/", "541":"6",
        "402":"7", "404":"8", "406":"9", "408":"10", "425":"11", "624":"12", "466":"13",
        "626":"14", "478":"15", "484":"16", "629":"17", "634":"18", "623":"19",
        "533":"C", "568":"G", "615":"M", "621":"N", "570":"CM"
    ]
    public static func load(directory: URL, allowedRoutes: [String: String] = trentoRoutes) throws -> Feed {
        func table(_ name: String, required: Bool = true) throws -> [[String: String]] {
            let url = directory.appendingPathComponent(name + ".txt")
            if !FileManager.default.fileExists(atPath: url.path) {
                if required { throw TransitError.invalid("GTFS privo di \(name).txt") }; return []
            }
            let text = try String(contentsOf: url, encoding: .utf8)
            return try CSV.rows(text)
        }
        let agency = try table("agency")
        guard agency.contains(where: { $0["agency_id"] == "12" && $0["agency_timezone"] == "Europe/Rome" }) else {
            throw TransitError.invalid("Operatore o fuso del feed non riconosciuto.")
        }
        guard try table("frequencies", required: false).isEmpty else {
            throw TransitError.invalid("Questo feed usa frequenze: aggiornamento non supportato, mantenuti gli orari precedenti.")
        }
        let rawRoutes = try table("routes")
        var routes = [String: Route](), warnings = [String]()
        for row in rawRoutes {
            guard let id = row["route_id"], let expected = allowedRoutes[id] else { continue }
            guard row["route_short_name"] == expected, row["agency_id"] == "12", row["route_type"] == "3" else {
                throw TransitError.invalid("La linea \(id) è cambiata: aggiornare la selezione del bacino.")
            }
            guard routes[id] == nil else { throw TransitError.invalid("Linea duplicata: \(id)") }
            routes[id] = Route(id: id, shortName: expected, longName: row["route_long_name"] ?? expected, color: row["route_color"] ?? "167C69")
        }
        guard !routes.isEmpty else { throw TransitError.invalid("Nessuna linea di Trento riconosciuta.") }
        let missing = Set(allowedRoutes.keys).subtracting(routes.keys)
        if !missing.isEmpty { warnings.append("Linee non presenti nel feed: " + missing.sorted().joined(separator: ", ")) }
        var stops = [String: Stop]()
        for row in try table("stops") {
            guard let id = row["stop_id"], let name = row["stop_name"], let lat = Double(row["stop_lat"] ?? ""),
                  let lon = Double(row["stop_lon"] ?? ""), (-90...90).contains(lat), (-180...180).contains(lon) else {
                throw TransitError.invalid("Coordinate o identificativi fermata non validi.")
            }
            guard stops[id] == nil else { throw TransitError.invalid("Fermata duplicata.") }
            stops[id] = Stop(id: id, code: row["stop_code"] ?? id, name: name, coordinate: Coordinate(lat, lon), wheelchair: Int(row["wheelchair_boarding"] ?? "") ?? 0)
        }
        let rawTrips = try table("trips").filter { routes[$0["route_id"] ?? ""] != nil }
        let tripIDs = Set(rawTrips.compactMap { $0["trip_id"] })
        guard tripIDs.count == rawTrips.count else { throw TransitError.invalid("Corse duplicate o senza ID.") }
        var times = [String: [StopTime]](), invalidTrips = Set<String>()
        for row in try table("stop_times") {
            guard let id = row["trip_id"], tripIDs.contains(id) else { continue }
            guard let stop = row["stop_id"], stops[stop] != nil, let seq = Int(row["stop_sequence"] ?? ""),
                  let arrival = ServiceClock.seconds(row["arrival_time"] ?? ""),
                  let departure = ServiceClock.seconds(row["departure_time"] ?? ""), arrival <= departure else {
                invalidTrips.insert(id); continue
            }
            let pickup = Int(row["pickup_type"] ?? "0") ?? 0, drop = Int(row["drop_off_type"] ?? "0") ?? 0
            guard (0...3).contains(pickup), (0...3).contains(drop) else { invalidTrips.insert(id); continue }
            times[id, default: []].append(StopTime(stopID: stop, sequence: seq, arrival: arrival, departure: departure, pickup: pickup, dropOff: drop))
        }
        var trips = [Trip]()
        for row in rawTrips {
            let id = row["trip_id"]!
            let sequence = (times[id] ?? []).sorted { $0.sequence < $1.sequence }
            let ordered = zip(sequence, sequence.dropFirst()).allSatisfy { $0.sequence < $1.sequence && $0.departure <= $1.arrival }
            guard !invalidTrips.contains(id), sequence.count >= 2, ordered else { invalidTrips.insert(id); continue }
            trips.append(Trip(id: id, routeID: row["route_id"]!, serviceID: row["service_id"] ?? "", headsign: row["trip_headsign"] ?? "", direction: row["direction_id"] ?? "", shapeID: row["shape_id"] ?? "", times: sequence))
        }
        guard !trips.isEmpty else { throw TransitError.invalid("Nessuna corsa valida.") }
        if !invalidTrips.isEmpty { warnings.append("Corse escluse per dati incompleti/non monotoni: \(invalidTrips.count)") }
        let usedStops = Set(trips.flatMap { $0.times.map(\.stopID) })
        stops = stops.filter { usedStops.contains($0.key) }
        let clock = ServiceClock(timezone: "Europe/Rome")
        let weekdays = ["sunday", "monday", "tuesday", "wednesday", "thursday", "friday", "saturday"]
        let services: [Service] = try table("calendar", required: false).map { row in
            guard let id = row["service_id"], let start = row["start_date"], let end = row["end_date"], clock.day(start) != nil, clock.day(end) != nil, start <= end,
                  weekdays.allSatisfy({ row[$0] == "0" || row[$0] == "1" }) else { throw TransitError.invalid("Calendario non valido.") }
            return Service(id: id, start: start, end: end, weekdays: weekdays.map { row[$0] == "1" })
        }
        let exceptions: [ServiceException] = try table("calendar_dates", required: false).map { row in
            guard let id = row["service_id"], let date = row["date"], clock.day(date) != nil, let type = row["exception_type"], ["1", "2"].contains(type) else { throw TransitError.invalid("Eccezione calendario non valida.") }
            return ServiceException(serviceID: id, date: date, added: type == "1")
        }
        let knownServices = Set(services.map(\.id)).union(exceptions.filter(\.added).map(\.serviceID))
        guard trips.allSatisfy({ knownServices.contains($0.serviceID) }) else { throw TransitError.invalid("Corse senza calendario.") }
        let info = try table("feed_info", required: false).first ?? [:]
        let start = info["feed_start_date"].flatMap { $0.isEmpty ? nil : $0 } ?? (services.map(\.start) + exceptions.filter(\.added).map(\.date)).min() ?? ""
        let end = info["feed_end_date"].flatMap { $0.isEmpty ? nil : $0 } ?? (services.map(\.end) + exceptions.filter(\.added).map(\.date)).max() ?? ""
        guard clock.day(start) != nil, clock.day(end) != nil, start <= end else { throw TransitError.invalid("Validità GTFS non determinabile.") }
        var transfers = [TransferRule]()
        for row in try table("transfers", required: false) {
            guard let from = row["from_stop_id"], let to = row["to_stop_id"], stops[from] != nil, stops[to] != nil else { continue }
            guard ["from_trip_id", "to_trip_id", "from_route_id", "to_route_id"].allSatisfy({ (row[$0] ?? "").isEmpty }),
                  let type = Int(row["transfer_type"] ?? "0"), (0...3).contains(type) else {
                throw TransitError.invalid("Regole di trasferimento avanzate non supportate; mantenuto il feed precedente.")
            }
            transfers.append(TransferRule(from: from, to: to, type: type, minimum: max(0, Int(row["min_transfer_time"] ?? "0") ?? 0)))
        }
        let shapeIDs = Set(trips.map(\.shapeID)).subtracting([""])
        var shapeRows = [String: [(Int, Coordinate)]]()
        for row in try table("shapes", required: false) {
            guard let id = row["shape_id"], shapeIDs.contains(id), let lat = Double(row["shape_pt_lat"] ?? ""), let lon = Double(row["shape_pt_lon"] ?? ""), let seq = Int(row["shape_pt_sequence"] ?? "") else { continue }
            shapeRows[id, default: []].append((seq, Coordinate(lat, lon)))
        }
        let shapes = shapeRows.mapValues { $0.sorted { $0.0 < $1.0 }.map { $0.1 } }
        return Feed(version: info["feed_version"] ?? "senza versione", timezone: "Europe/Rome", start: start, end: end, importedAt: Date(), stops: stops, routes: routes, trips: trips, services: services, exceptions: exceptions, transfers: transfers, shapes: shapes, warnings: warnings)
    }
}
