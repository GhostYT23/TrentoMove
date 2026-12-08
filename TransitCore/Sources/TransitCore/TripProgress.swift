import Foundation
import CoreFoundation

/// BusOne projects vehicle positions; all progress from this integration is a simulation.
public struct TripProgress: Sendable, Equatable {
    public enum Phase: Sendable, Equatable { case atStop, approaching }
    public let sequence: Int
    public let phase: Phase
    public let observedAt: Date
}

public struct VehiclePositionSnapshot: Sendable {
    private struct Entry: Sendable {
        let tripID: String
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
            return Entry(tripID: id, serviceDate: field(trip, "startDate", "start_date") as? String,
                         routeID: field(trip, "routeId", "route_id") as? String,
                         sequence: integer(field(vehicle, "currentStopSequence", "current_stop_sequence")),
                         stopID: field(vehicle, "stopId", "stop_id") as? String,
                         status: enumValue(field(vehicle, "currentStatus", "current_status"), default: "IN_TRANSIT_TO"),
                         relationship: enumValue(field(trip, "scheduleRelationship", "schedule_relationship"), default: "SCHEDULED"),
                         timestamp: instant(vehicle["timestamp"]))
        }
    }

    public func progress(for run: TripOccurrence, identity: RealtimeIdentity? = nil, now: Date) -> TripProgress? {
        func fresh(_ stamp: Date?) -> Bool { stamp.map { (-60...300).contains(now.timeIntervalSince($0)) } ?? false }
        guard fresh(timestamp) else { return nil }
        let candidates = entries.filter { $0.tripID == (identity?.tripID ?? run.trip.id) && $0.serviceDate == run.serviceDate }
        guard candidates.count == 1, let entry = candidates.first, fresh(entry.timestamp),
              let stamp = entry.timestamp,
              entry.routeID == nil || entry.routeID == (identity?.routeID ?? run.route.id),
              ["SCHEDULED", "0"].contains(entry.relationship),
              entry.sequence != nil || entry.stopID != nil else { return nil }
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
        return TripProgress(sequence: stop.sequence, phase: phase, observedAt: stamp)
    }
}
