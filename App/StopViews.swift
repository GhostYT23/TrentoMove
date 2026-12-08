import SwiftUI
import TransitCore

struct StopIdentityLabel: View {
    @EnvironmentObject private var model: AppModel
    let stop: Stop
    private var nextStops: String {
        var seen = Set<String>()
        let names = model.directions.directions(at: stop.id).map { $0.nextStop.name }.filter { seen.insert($0).inserted }
        return names.prefix(2).joined(separator: " / ") + (names.count > 2 ? " · altre varianti" : "")
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(stop.name).foregroundStyle(.primary)
            Text(model.directions.summary(at: stop.id)).font(.subheadline).foregroundStyle(Color.brand)
            if !nextStops.isEmpty { Text("Poi: \(nextStops)").font(.caption).foregroundStyle(.secondary) }
            Text("Palina \(stop.code)").font(.caption).foregroundStyle(.secondary)
        }.accessibilityElement(children: .combine)
    }
}

struct EndpointLabel: View {
    @EnvironmentObject private var model: AppModel
    let place: Place?
    let placeholder: String
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(place?.name ?? placeholder)
            if let summary = model.directionSummary(for: place) {
                Text(summary).font(.caption).foregroundStyle(Color.brand).lineLimit(2)
            }
            if let id = place?.stopID, let stop = model.feed?.stops[id] {
                Text("Palina \(stop.code)").font(.caption2).foregroundStyle(.secondary)
            }
        }
    }
}

struct StopDirectionsSection: View {
    @EnvironmentObject private var model: AppModel
    let stop: Stop
    var routeID: String? = nil
    private var options: [StopDirection] {
        model.directions.directions(at: stop.id).filter { routeID == nil || $0.route.id == routeID }
    }
    var body: some View {
        Section("Da questa palina") {
            if options.isEmpty { Text("Nessuna direzione di salita disponibile negli orari.").foregroundStyle(.secondary) }
            ForEach(options) { direction in
                HStack(alignment: .top, spacing: 12) {
                    RouteBadge(route: direction.route)
                    VStack(alignment: .leading, spacing: 5) {
                        Text("Verso \(direction.headsign)").font(.subheadline.weight(.semibold))
                        Text("Poi: \(direction.nextStop.name)").font(.caption).foregroundStyle(.secondary)
                    }
                }.padding(.vertical, 3)
            }
            Text("I versi sono ricavati dalle singole corse. La stessa palina può servire linee o varianti diverse: controlla il capolinea del bus e le partenze della data scelta.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }
}

struct BoardingRecommendationView: View {
    let journey: Journey
    let comparedStops: Int
    var mode: SearchMode = .now
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let advice = BoardingAdvice(journey: journey) {
                Label("Fermata consigliata per il tuo arrivo", systemImage: "location.fill").font(.subheadline.bold()).foregroundStyle(Color.brand)
                Text(advice.stop.name).font(.title3.bold())
                Text("Palina \(advice.stop.code)").font(.caption).foregroundStyle(.secondary)
                HStack(alignment: .top) {
                    RouteBadge(route: advice.route)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Verso \(advice.headsign)").font(.subheadline.weight(.semibold))
                        if let next = advice.nextStop { Text("Fermata successiva: \(next.name)").font(.caption).foregroundStyle(.secondary) }
                    }
                }
                Label("\(Int(advice.walkingMeters.rounded())) m · \(Int(ceil(Double(advice.walkingSeconds)/60))) min a piedi", systemImage: "figure.walk")
                    .font(.subheadline)
                HStack {
                    Text("Bus alle"); Text(advice.departure, style: .time).bold()
                    Spacer()
                    Text("Arrivo"); Text(advice.arrival, style: .time).bold()
                }.font(.subheadline)
                Text("Attesa alla fermata: circa \(Int(ceil(Double(advice.waitingSeconds)/60))) min · \(advice.changes == 0 ? "nessun cambio" : "\(advice.changes) cambi")")
                    .font(.caption).foregroundStyle(.secondary)
                Text("\(mode == .arrive || mode == .last ? "Partenza più tarda entro l’arrivo richiesto" : "Arrivo più presto tra i percorsi trovati"), considerando camminata, attesa e coincidenze. Confrontate \(comparedStops) fermate entro 1,2 km.")
                    .font(.caption).foregroundStyle(.secondary)
            } else {
                Label("Per questa destinazione conviene camminare", systemImage: "figure.walk").font(.headline).foregroundStyle(Color.brand)
                Text("Il percorso a piedi è la soluzione consigliata per l’orario scelto, senza attese o cambi.").font(.subheadline)
            }
            Text("Orari programmati · tocca un percorso per le indicazioni").font(.caption2).foregroundStyle(.secondary)
        }.padding(16).frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.brand.opacity(0.08), in: RoundedRectangle(cornerRadius: 18))
    }
}


struct CompactEndpointLabel: View {
    @EnvironmentObject private var model: AppModel
    let place: Place?
    let placeholder: String
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(place?.name ?? placeholder).font(.subheadline.weight(.medium)).lineLimit(2)
            if let id = place?.stopID, let stop = model.feed?.stops[id] {
                Text("\(model.directions.summary(at: id)) · \(stop.code)").font(.caption2).foregroundStyle(.secondary).lineLimit(2)
            }
        }
    }
}
