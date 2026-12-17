import Foundation
import CoreFoundation

/// BusOne projects vehicle positions; all progress from this integration is a simulation.
public struct TripProgress: Sendable, Equatable {
    public enum Phase: Sendable, Equatable { case atStop, approaching }
    public let sequence: Int
    public let phase: Phase
    public let observedAt: Date
    /// Fraction along the reported segment, only when geometry is usable.
    public let fraction: Double?
}

public struct VehiclePositionSnapshot: Sendable {
    private struct Entry: Sendable {
        let tripID: String
        let vehicleID: String?
        let coordinate: Coordinate?
        let serviceDate: String?
        let routeID: String?
        let sequence: Int?
        let stopID: String?
        let status: String
        let relationship: String
        let timestamp: Date?
    }
    public let timestamp: Date?
    private let entries: [Entry]

    public init(data: Data) throws {
        func field(_ row: [String: Any], _ camel: String, _ snake: String) -> Any? { row[camel] ?? row[snake] }
        func integer(_ value: Any?) -> Int? {
            if let s = value as? String { return Int(s) }
            if let n = value as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID() { return Int(n.stringValue) }
            return nil
        }
        func coordinate(_ raw: Any?) -> Coordinate? {
            guard let object = raw as? [String: Any],
                  let lat = object["latitude"] as? NSNumber, let lon = object["longitude"] as? NSNumber,
                  CFGetTypeID(lat) != CFBooleanGetTypeID(), CFGetTypeID(lon) != CFBooleanGetTypeID(),
                  (-90...90).contains(lat.doubleValue), (-180...180).contains(lon.doubleValue) else { return nil }
            return Coordinate(lat.doubleValue, lon.doubleValue)
        }
        func instant(_ value: Any?) -> Date? {
            integer(value).flatMap { $0 > 0 ? Date(timeIntervalSince1970: Double($0)) : nil }
        }
        func enumValue(_ value: Any?, default fallback: String) -> String {
            guard let value else { return fallback }
            return value as? String ?? integer(value).map(String.init) ?? "INVALID"
        }
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let header = root["header"] as? [String: Any],
              field(header, "gtfsRealtimeVersion", "gtfs_realtime_version") as? String != nil,
              ["FULL_DATASET", "0"].contains(enumValue(header["incrementality"], default: "0")) else {
            throw TransitError.invalid("Feed di avanzamento non riconosciuto o differenziale.")
        }
        timestamp = instant(header["timestamp"])
        entries = (root["entity"] as? [[String: Any]] ?? []).compactMap { entity in
            guard field(entity, "isDeleted", "is_deleted") as? Bool != true,
                  let vehicle = entity["vehicle"] as? [String: Any],
                  let trip = vehicle["trip"] as? [String: Any],
                  let id = field(trip, "tripId", "trip_id") as? String else { return nil }
            if let rawSequence = field(vehicle, "currentStopSequence", "current_stop_sequence") {
                guard let sequence = integer(rawSequence), sequence >= 0 else { return nil }
            }
            if let rawDate = field(trip, "startDate", "start_date"), !(rawDate is String) { return nil }
            return Entry(tripID: id, vehicleID: (vehicle["vehicle"] as? [String: Any])?["id"] as? String,
                         coordinate: coordinate(vehicle["position"]), serviceDate: field(trip, "startDate", "start_date") as? String,
                         routeID: field(trip, "routeId", "route_id") as? String,
                         sequence: integer(field(vehicle, "currentStopSequence", "current_stop_sequence")),
                         stopID: field(vehicle, "stopId", "stop_id") as? String,
                         status: enumValue(field(vehicle, "currentStatus", "current_status"), default: "IN_TRANSIT_TO"),
                         relationship: enumValue(field(trip, "scheduleRelationship", "schedule_relationship"), default: "SCHEDULED"),
                         timestamp: instant(vehicle["timestamp"]))
        }
    }

    public func progress(for run: TripOccurrence, identity: RealtimeIdentity? = nil, now: Date,
                         updates: RealtimeSnapshot? = nil, feed: Feed? = nil) -> TripProgress? {
        func fresh(_ stamp: Date?) -> Bool { stamp.map { (-60...300).contains(now.timeIntervalSince($0)) } ?? false }
        guard fresh(timestamp) else { return nil }
        let candidates = entries.filter { $0.tripID == (identity?.tripID ?? run.trip.id) && ($0.serviceDate == run.serviceDate || $0.serviceDate == nil) }
        guard candidates.count == 1, let entry = candidates.first, fresh(entry.timestamp),
              let stamp = entry.timestamp,
              entry.routeID == nil || entry.routeID == (identity?.routeID ?? run.route.id),
              ["SCHEDULED", "0"].contains(entry.relationship),
              entry.sequence != nil || entry.stopID != nil else { return nil }
        if entry.serviceDate == nil {
            guard entry.routeID == (identity?.routeID ?? run.route.id),
                  updates?.confirmsPosition(for: run, identity: identity, now: now,
                                             vehicleID: entry.vehicleID, stamp: stamp) == true else { return nil }
        }
        let stops = run.trip.times.filter { time in
            let sequence = identity == nil ? time.sequence : identity?.sequences[time.sequence]
            let stopID = identity == nil ? time.stopID : identity?.stopIDs[time.stopID]
            return (entry.sequence == nil || entry.sequence == sequence) && (entry.stopID == nil || entry.stopID == stopID)
        }
        guard stops.count == 1, let stop = stops.first else { return nil }
        // GTFS specifies that current_status is ignored without current_stop_sequence.
        let status = entry.sequence == nil ? "IN_TRANSIT_TO" : entry.status
        let phase: TripProgress.Phase
        switch status {
        case "STOPPED_AT", "1": phase = .atStop
        case "INCOMING_AT", "IN_TRANSIT_TO", "0", "2": phase = .approaching
        default: return nil
        }
        if let state = updates?.estimate(for: run, at: stop, now: now, identity: identity).state,
           [.skipped, .cancelled, .unmatched].contains(state) { return nil }
        var fraction: Double?
        if phase == .approaching, let point = entry.coordinate, let feed,
           let i = run.trip.times.firstIndex(of: stop), i > 0,
           let start = feed.stops[run.trip.times[i-1].stopID]?.coordinate,
           let end = feed.stops[stop.stopID]?.coordinate {
            fraction = Self.progress(of: point, from: start, to: end, shape: feed.shapes[run.trip.shapeID])
        }
        return TripProgress(sequence: stop.sequence, phase: phase, observedAt: stamp, fraction: fraction)
    }

    // Project the provider's simulated point onto just the reported leg,
    // never onto a different part of a loop or an adjacent service.
    private static func progress(of point: Coordinate, from start: Coordinate, to end: Coordinate,
                                 shape: [Coordinate]?) -> Double? {
        let scale = cos(point.latitude * .pi / 180)
        func local(_ p: Coordinate) -> (Double, Double) {
            ((p.longitude - point.longitude) * scale * 111_195, (p.latitude - point.latitude) * 111_195)
        }
        var path = [start, end]
        if let shape, shape.count > 1 {
            func nearest(_ p: Coordinate, from i: Int) -> Int {
                var best = i, closest = Double.infinity
                for j in i..<shape.count {
                    let d = shape[j].distance(to: p)
                    if d < closest { closest = d; best = j }
                }
                return best
            }
            let a = nearest(start, from: 0), b = nearest(end, from: a)
            if a < b, shape[a].distance(to: start) <= 50, shape[b].distance(to: end) <= 50 {
                path = Array(shape[a...b])
            }
        }
        var length = 0.0, along = 0.0, closest = Double.infinity
        for (a,b) in zip(path, path.dropFirst()) {
            let (x,y) = local(a), (u,v) = local(b)
            let dx = u-x, dy = v-y, segment = hypot(dx, dy)
            guard segment > 0 else { continue }
            let t = min(1, max(0, -(x*dx+y*dy)/(segment*segment)))
            let error = hypot(x+t*dx, y+t*dy)
            if error < closest { closest = error; along = length + t*segment }
            length += segment
        }
        guard length > 0, closest <= 50 else { return nil }
        return along / length
    }
}
