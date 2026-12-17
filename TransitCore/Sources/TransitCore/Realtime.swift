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
    public static func tripDelayLabel(_ seconds: Int) -> String {
        if seconds == 0 { return "Corsa in orario" }
        return seconds > 0 ? "Ritardo corsa +\(interval(seconds))" : "Anticipo corsa \(interval(seconds))"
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
    private struct Run: Sendable {
        let tripID: String
        let date: String?
        let routeID: String?
        let timestamp: Date?
        let relation: String
        let updates: [Update]
        let delay: Int?
        let vehicleID: String?
        let startTime: String?
    }
    public let timestamp: Date?
    private let runs: [String: [Run]]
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
                              relation: relation(trip), updates: updates,
                              delay: integer(object["delay"]).flatMap { (-86400...86400).contains($0) ? $0 : nil },
                              vehicleID: (object["vehicle"] as? [String: Any])?["id"] as? String,
                              startTime: value(trip, "startTime", "start_time") as? String))
        }
        runs = Dictionary(grouping: parsed, by: \.tripID)
    }

    private enum Match {
        case unavailable(LiveState, Date? = nil)
        case matched(Run)
    }

    private func match(_ occurrence: TripOccurrence, now: Date, identity: RealtimeIdentity?) -> Match {
        func fresh(_ date: Date?) -> Bool {
            date.map { (-60...300).contains(now.timeIntervalSince($0)) } ?? false
        }
        guard fresh(timestamp) else { return .unavailable(.stale) }
        let candidates = runs[identity?.tripID ?? occurrence.trip.id]?.filter { $0.date == occurrence.serviceDate }
        guard let candidates, candidates.count == 1, let run = candidates.first else { return .unavailable(.noData) }
        guard run.routeID == nil || run.routeID == (identity?.routeID ?? occurrence.route.id),
              run.startTime == nil || run.startTime.flatMap(ServiceClock.seconds) == occurrence.trip.times.first?.departure
        else { return .unavailable(.unmatched) }
        guard fresh(run.timestamp) else { return .unavailable(.stale, run.timestamp) }
        if ["CANCELED","CANCELLED","3","DELETED","7"].contains(run.relation) {
            return .unavailable(.cancelled, run.timestamp)
        }
        guard ["SCHEDULED","0"].contains(run.relation) else { return .unavailable(.unmatched) }
        // Every stop must map unambiguously, including loops and remote sequences.
        let times = occurrence.trip.times
        func matches(_ update: Update, _ time: StopTime) -> Bool {
            let sequence = identity == nil ? time.sequence : identity?.sequences[time.sequence]
            let stopID = identity == nil ? time.stopID : identity?.stopIDs[time.stopID]
            return (update.sequence == nil || update.sequence == sequence)
                && (update.stopID == nil || update.stopID == stopID)
        }
        // Full BusOne updates follow timetable order. Sparse updates and
        // repeated stops without a sequence still require a unique match.
        var seen = Set<Int>()
        for (index, update) in run.updates.enumerated() {
            if update.sequence != nil, times.indices.contains(index), matches(update, times[index]) {
                guard seen.insert(times[index].sequence).inserted else { return .unavailable(.unmatched) }
                continue
            }
            guard update.sequence != nil || update.stopID != nil else { return .unavailable(.unmatched) }
            let candidates = times.filter { matches(update, $0) }
            guard candidates.count == 1, seen.insert(candidates[0].sequence).inserted else { return .unavailable(.unmatched) }
        }
        return .matched(run)
    }

    /// The current delay of the trip is not a measurement at any one stop.
    public func tripDelay(for occurrence: TripOccurrence, now: Date, identity: RealtimeIdentity? = nil) -> Int? {
        guard case .matched(let run) = match(occurrence, now: now, identity: identity) else { return nil }
        return run.delay
    }

    // BusOne sometimes omits start_date in VehiclePositions. Bind only to a
    // unique, fresh, dated TripUpdate, never to the device's calendar day.
    func confirmsPosition(for occurrence: TripOccurrence, identity: RealtimeIdentity?, now: Date,
                          vehicleID: String?, stamp: Date) -> Bool {
        guard arrivalPolicy == .busOneObservedHistory,
              case .matched(let run) = match(occurrence, now: now, identity: identity),
              let observed = run.timestamp, abs(stamp.timeIntervalSince(observed)) <= 120,
              let vehicleID, !vehicleID.isEmpty, run.vehicleID == vehicleID,
              run.routeID == (identity?.routeID ?? occurrence.route.id),
              runs[run.tripID]?.filter({ $0.vehicleID == vehicleID }).count == 1 else { return false }
        let offset = Double(run.delay ?? 0)
        return stamp >= occurrence.departure.addingTimeInterval(offset)
            && stamp <= occurrence.arrival.addingTimeInterval(offset + 300)
    }

    public func estimate(for occurrence: TripOccurrence, at stop: StopTime, departure: Bool = false, now: Date = Date(), identity: RealtimeIdentity? = nil) -> LiveEstimate {
        func result(_ state: LiveState, _ predicted: Date? = nil, _ delay: Int? = nil, _ observed: Date? = nil, _ actual: Date? = nil, _ uncertainty: Int? = nil) -> LiveEstimate {
            LiveEstimate(state: state, predicted: predicted, delay: delay, observedAt: observed, actualArrival: actual, arrivalUncertainty: uncertainty)
        }
        let run: Run
        switch match(occurrence, now: now, identity: identity) {
        case .unavailable(let state, let stamp): return result(state, nil, nil, stamp)
        case .matched(let value): run = value
        }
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
        // Some BusOne snapshots project the whole route from the instant
        // of publication, including stops already behind the bus. A projected
        // origin at the update timestamp is not an observed late departure.
        let projectionUncertainty = 600
        if arrivalPolicy == .busOneObservedHistory, let stamp = run.timestamp,
           let first = run.updates.first, let origin = first.arrival ?? first.departure,
           let epoch = origin.time, Double(epoch) == stamp.timeIntervalSince1970,
           (origin.uncertainty ?? 0) >= projectionUncertainty, (event.uncertainty ?? 0) >= projectionUncertainty,
           predicted >= stamp, (predicted == stamp || run.delay.map({ scheduled.addingTimeInterval(Double($0)) < stamp }) == true) {
            return result(.noData, nil, nil, stamp)
        }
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
