import Foundation

/// Presentation policy is separate from Pareto routing: saving a tiny walk is not
/// a reason to show a next-day departure beside a 30-minute urban trip.
public enum JourneySelection {
    public static func select(_ journeys: [Journey], mode: SearchMode, limit: Int = 3) -> [Journey] {
        let reverse = mode == .arrive || mode == .last
        let reasonable = journeys.filter { journey in
            guard !journey.legs.isEmpty, journey.duration >= 0, journey.duration <= 3*3600 else { return false }
            for (index, leg) in journey.legs.enumerated() where leg.kind == .bus {
                let arrivalAtStop = index > 0 ? journey.legs[index-1].arrival : leg.departure
                let wait = leg.departure.timeIntervalSince(arrivalAtStop)
                if wait > (journey.legs[..<index].contains { $0.kind == .bus } ? 45*60 : 60*60) { return false }
            }
            return true
        }.sorted {
            if reverse && $0.departure != $1.departure { return $0.departure > $1.departure }
            if $0.arrival != $1.arrival { return $0.arrival < $1.arrival }
            if $0.changes != $1.changes { return $0.changes < $1.changes }
            return $0.walkSeconds < $1.walkSeconds
        }
        guard let best = reasonable.first else { return [] }
        let allowance = max(20*60, best.duration*0.5)
        var signatures = Set<String>()
        return Array(reasonable.filter { journey in
            guard journey.duration <= best.duration + allowance else { return false }
            if reverse && best.departure.timeIntervalSince(journey.departure) > allowance { return false }
            let signature = journey.buses.isEmpty ? "walking" : journey.buses.map {
                "\($0.tripID ?? ""):\($0.from.stopID ?? $0.from.id)>\($0.to.stopID ?? $0.to.id):\($0.departure.timeIntervalSince1970)"
            }.joined(separator: "|")
            return signatures.insert(signature).inserted
        }.prefix(max(0,limit)))
    }
}
