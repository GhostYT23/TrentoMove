import Foundation
import CoreFoundation

public enum LiveState: String, Sendable {
    case onTime, early, late, noData, stale, unmatched, cancelled, skipped
}
public struct LiveEstimate: Sendable {
    public let state: LiveState
    public let predicted: Date?
    public let delay: Int?
    public let observedAt: Date?
    public var actualArrival: Date? = nil
    public var arrivalUncertainty: Int? = nil
    public var label: String {
        switch state {
        case .onTime: return "In orario"
        case .early: return "Anticipo \(Self.interval(delay ?? 0))"
        case .late: return "Ritardo \(Self.interval(delay ?? 0))"
        case .noData: return "Nessun dato realtime disponibile"
        case .stale: return "Dato realtime non aggiornato"
        case .unmatched: return "Corsa non associabile al realtime"
        case .cancelled: return "Corsa cancellata"
        case .skipped: return "Fermata saltata"
        }
    }
    private static func interval(_ seconds: Int) -> String {
        let n = abs(seconds)
        return n < 60 ? "\(n) s" : "\(Int((Double(n)/60).rounded())) min"
    }
}

/// Conservative GTFS-RT JSON reader. Missing delay is never interpreted as zero.
/// This adapter accepts protobuf JSON camelCase and common snake_case exports.
public struct RealtimeSnapshot: Sendable {
    public enum ArrivalPolicy: Sendable {
        case explicitZeroUncertainty
        // BusOne documents that past non-NO_DATA events are observed passages;
        // measured passages may retain nonzero/unknown measurement uncertainty.
        // Never enable this policy for an arbitrary GTFS-RT provider.
        case busOneObservedHistory
    }
    private let arrivalPolicy: ArrivalPolicy
    struct Event: Sendable { var delay: Int?; var time: Int?; var uncertainty: Int?; var validUncertainty: Bool }
    struct Update: Sendable { var sequence: Int?; var stopID: String?; var relation: String; var arrival: Event?; var departure: Event? }
    struct Run: Sendable { var tripID: String; var date: String?; var routeID: String?; var timestamp: Date?; var relation: String; var updates: [Update] }
    public let timestamp: Date?
    private let runs: [Run]
    public init(data: Data, arrivalPolicy: ArrivalPolicy = .explicitZeroUncertainty) throws {
        self.arrivalPolicy = arrivalPolicy
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let header = root["header"] as? [String: Any],
              header["gtfsRealtimeVersion"] != nil || header["gtfs_realtime_version"] != nil else {
            throw TransitError.invalid("Risposta realtime non riconosciuta.")
        }
        func value(_ object: [String: Any], _ camel: String, _ snake: String) -> Any? { object[camel] ?? object[snake] }
        func integer(_ x: Any?) -> Int? {
            if let s = x as? String { return Int(s) }
            if let n = x as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID() { return Int(n.stringValue) }
            return nil
        }
        func instant(_ x: Any?) -> Date? { integer(x).flatMap { $0 > 0 ? Date(timeIntervalSince1970: Double($0)) : nil } }
        func relation(_ object: [String: Any]) -> String {
            if let s = value(object, "scheduleRelationship", "schedule_relationship") as? String { return s }
            return integer(value(object, "scheduleRelationship", "schedule_relationship")).map(String.init) ?? "SCHEDULED"
        }
        func event(_ x: Any?) -> Event? {
            guard let object = x as? [String: Any] else { return nil }
            return Event(delay: integer(object["delay"]), time: integer(object["time"]), uncertainty: integer(object["uncertainty"]),
                         validUncertainty: object["uncertainty"] == nil || integer(object["uncertainty"]).map { $0 >= 0 } == true)
        }
        let incrementality = header["incrementality"]
        guard (incrementality as? String != "DIFFERENTIAL"), integer(incrementality) != 1 else {
            throw TransitError.invalid("Feed realtime differenziale non supportato.")
        }
        timestamp = instant(header["timestamp"])
        var parsed = [Run]()
        for entity in root["entity"] as? [[String: Any]] ?? [] {
            guard value(entity, "isDeleted", "is_deleted") as? Bool != true,
                  let object = value(entity, "tripUpdate", "trip_update") as? [String: Any],
                  let trip = object["trip"] as? [String: Any],
                  let id = value(trip, "tripId", "trip_id") as? String else { continue }
            let updates = (value(object, "stopTimeUpdate", "stop_time_update") as? [[String: Any]] ?? []).map { row in
                Update(sequence: integer(value(row,"stopSequence","stop_sequence")), stopID: value(row,"stopId","stop_id") as? String,
                       relation: relation(row), arrival: event(row["arrival"]), departure: event(row["departure"]))
            }
            parsed.append(Run(tripID: id, date: value(trip,"startDate","start_date") as? String,
                              routeID: value(trip,"routeId","route_id") as? String, timestamp: instant(object["timestamp"]),
                              relation: relation(trip), updates: updates))
        }
        runs = parsed
    }

    public func estimate(for occurrence: TripOccurrence, at stop: StopTime, departure: Bool = false, now: Date = Date(), identity: RealtimeIdentity? = nil) -> LiveEstimate {
        func result(_ state: LiveState, _ predicted: Date? = nil, _ delay: Int? = nil, _ observed: Date? = nil, _ actual: Date? = nil, _ uncertainty: Int? = nil) -> LiveEstimate {
            LiveEstimate(state: state, predicted: predicted, delay: delay, observedAt: observed, actualArrival: actual, arrivalUncertainty: uncertainty)
        }
        func fresh(_ date: Date?) -> Bool { date.map { now.timeIntervalSince($0) >= -60 && now.timeIntervalSince($0) <= 300 } ?? false }
        guard fresh(timestamp) else { return result(.stale) }
        let candidates = runs.filter { $0.tripID == (identity?.tripID ?? occurrence.trip.id) && $0.date == occurrence.serviceDate }
        guard candidates.count == 1, let run = candidates.first else { return result(.noData) }
        guard run.routeID == nil || run.routeID == (identity?.routeID ?? occurrence.route.id) else { return result(.unmatched) }
        guard fresh(run.timestamp) else { return result(.stale, nil, nil, run.timestamp) }
        // Date, route, trip and every supplied stop identity must agree with the static feed.
        for update in run.updates {
            let matching = occurrence.trip.times.filter { time in
                (update.sequence == nil || update.sequence == (identity?.sequences[time.sequence] ?? time.sequence)) && (update.stopID == nil || update.stopID == (identity?.stopIDs[time.stopID] ?? time.stopID))
            }
            guard (update.sequence != nil || update.stopID != nil), matching.count == 1 else { return result(.unmatched) }
        }
        if ["CANCELED","CANCELLED","3","DELETED","7"].contains(run.relation) { return result(.cancelled, nil, nil, run.timestamp) }
        guard ["SCHEDULED","0"].contains(run.relation) else { return result(.unmatched) }
        let updates = run.updates.filter { ($0.sequence == nil || $0.sequence == (identity?.sequences[stop.sequence] ?? stop.sequence)) && ($0.stopID == nil || $0.stopID == (identity?.stopIDs[stop.stopID] ?? stop.stopID)) }
        guard updates.count == 1, let update = updates.first else { return result(.noData) }
        if ["SKIPPED","1"].contains(update.relation) { return result(.skipped, nil, nil, run.timestamp) }
        guard ["SCHEDULED","0"].contains(update.relation) else { return result(.noData) }
        // Do not substitute a departure prediction for an arrival, nor propagate an earlier delay.
        guard let event = departure ? update.departure : update.arrival else { return result(.noData) }
        let scheduled = occurrence.scheduled(stop, departure: departure)
        let predicted: Date
        if let epoch = event.time, epoch > 0 { predicted = Date(timeIntervalSince1970: Double(epoch)) }
        else if let delay = event.delay, abs(Double(delay)) <= 86400 { predicted = scheduled.addingTimeInterval(Double(delay)) }
        else { return result(.noData) }
        let difference = predicted.timeIntervalSince(scheduled)
        guard abs(difference) <= 86400 else { return result(.noData) }
        let delay = Int(difference.rounded())
        // A future forecast does not become a measured arrival just because time passes.
        // Require an absolute event and a later source observation, not just a newer
        // device clock or header. BusOne's documented history contract is opt-in.
        let observedEvent = arrivalPolicy == .busOneObservedHistory
            ? event.validUncertainty : event.uncertainty == 0
        let confirmed = !departure && (event.time ?? 0) > 0 && observedEvent &&
            predicted <= now && predicted <= (run.timestamp ?? .distantPast) &&
            predicted <= (timestamp ?? .distantPast)
        return result(delay == 0 ? .onTime : (delay < 0 ? .early : .late), predicted, delay, run.timestamp, confirmed ? predicted : nil, confirmed ? event.uncertainty : nil)
    }
}
