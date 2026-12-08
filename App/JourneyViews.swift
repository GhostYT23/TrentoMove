import SwiftUI
import MapKit
import UserNotifications
import TransitCore

struct RouteBadge: View {
    let route: Route
    private var badgeForeground: Color {
        let n = UInt64(route.color, radix: 16) ?? 0x167C69
        func linear(_ x: UInt64) -> Double { let v = Double(x)/255; return v <= 0.04045 ? v/12.92 : pow((v+0.055)/1.055, 2.4) }
        let luminance = 0.2126*linear((n >> 16) & 255) + 0.7152*linear((n >> 8) & 255) + 0.0722*linear(n & 255)
        return luminance > 0.179 ? .black : .white
    }
    var body: some View {
        Text(route.shortName).font(.system(.headline, design: .rounded).bold()).foregroundStyle(badgeForeground)
            .padding(.horizontal, 11).padding(.vertical, 6).background(Color(hex: route.color), in: RoundedRectangle(cornerRadius: 9))
            .fixedSize(horizontal: true, vertical: false)
            .accessibilityLabel("Autobus \(route.shortName)")
    }
}
struct JourneyCard: View {
    let journey: Journey
    var title: String = "Percorso"
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(title.uppercased()).font(.system(size: 10, weight: .bold)).tracking(1).foregroundStyle(Color.brand)
                Spacer()
                Text("\(Int(ceil(journey.duration/60))) min").font(.title2.bold())
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) { routeStrip; Spacer(minLength: 0); timeStrip }.fixedSize(horizontal: true, vertical: false)
                VStack(alignment: .leading, spacing: 10) {
                    ScrollView(.horizontal, showsIndicators: false) { routeStrip }
                    timeStrip
                }
            }
            HStack {
                Label("\(Int(ceil(Double(journey.walkSeconds)/60))) min a piedi", systemImage: "figure.walk")
                Spacer()
                Text(journey.buses.isEmpty ? "" : (journey.changes == 0 ? "Diretto" : "\(journey.changes) cambi"))
            }.font(.caption).foregroundStyle(.secondary)
            if let first = journey.buses.first {
                Text("Sali a \(first.from.name) · palina \(first.stops.first?.code ?? "")").font(.caption).fontWeight(.medium)
                Text("Verso \(first.headsign ?? first.to.name)").font(.caption).foregroundStyle(.secondary)
                if let next = first.stops.dropFirst().first { Text("Poi: \(next.name)").font(.caption2).foregroundStyle(.secondary) }
            }
            if !Calendar.current.isDate(journey.departure, inSameDayAs: journey.arrival) { Text(journey.arrival, format: .dateTime.day().month()).font(.caption) }
        }.padding(15).background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18))
    }
    private var routeStrip: some View {
        HStack(spacing: 7) {
            if journey.buses.isEmpty { Label("A piedi", systemImage: "figure.walk").font(.headline) }
            ForEach(Array(journey.buses.enumerated()), id: \.element.id) { index, leg in
                if index > 0 { Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary) }
                if let route = leg.route { RouteBadge(route: route) }
            }
        }
    }
    private var timeStrip: some View {
        HStack(spacing: 7) {
            Text(journey.departure, style: .time)
            Text("→").foregroundStyle(.secondary)
            Text(journey.arrival, style: .time)
        }.font(.subheadline.monospacedDigit().weight(.medium)).lineLimit(1).fixedSize(horizontal: true, vertical: false)
    }
}
struct JourneyMap: View {
    let journey: Journey
    var body: some View {
        StableMapSurface {
        Map {
            ForEach(journey.legs) { leg in
                if leg.points.count > 1 {
                    MapPolyline(coordinates: leg.points.map(\.cl)).stroke(leg.kind == .walking ? .gray : Color(hex: leg.route?.color ?? "167C69"), style: StrokeStyle(lineWidth: leg.kind == .walking ? 4 : 6, dash: leg.kind == .walking ? [5,5] : []))
                }
                if leg.kind == .bus {
                    ForEach(Array(leg.stops.enumerated()), id: \.offset) { _, stop in
                        Annotation(stop.name, coordinate: stop.coordinate.cl) { Circle().fill(Color(hex: leg.route?.color ?? "167C69")).frame(width: 9, height: 9).overlay(Circle().stroke(.white, lineWidth: 1)) }
                    }
                }
            }
            if let first = journey.legs.first, let last = journey.legs.last {
                Marker("Partenza", coordinate: first.from.coordinate.cl).tint(Color.brand)
                Marker("Arrivo", coordinate: last.to.coordinate.cl).tint(.orange)
            }
        }.mapStyle(.standard(pointsOfInterest: .excludingAll))
        }
    }
}
struct JourneyDetailView: View {
    @Environment(\.dismiss) private var dismiss
    let journey: Journey
    @State private var navigating = false
    @State private var notice: String?
    var body: some View {
        NavigationStack {
            GeometryReader { geometry in
                let wide = geometry.size.width > geometry.size.height
                let layout = wide ? AnyLayout(HStackLayout(spacing: 0)) : AnyLayout(VStackLayout(spacing: 0))
                layout {
                    JourneyMap(journey: journey)
                        .frame(width: wide ? geometry.size.width * 0.46 : nil,
                               height: wide ? nil : geometry.size.height * 0.32)
                    ScrollView { itineraryContent.padding(wide ? 16 : 20) }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }.background(Color(uiColor: .systemGroupedBackground))
                .safeAreaInset(edge: .bottom) {
                    Button { navigating = true } label: { Label("Avvia viaggio", systemImage: "location.north.fill").fontWeight(.semibold).frame(maxWidth: .infinity).padding(10) }
                        .buttonStyle(.borderedProminent).padding().background(.regularMaterial)
                }
                .navigationTitle("Il percorso").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Chiudi") { dismiss() } } }
                .fullScreenCover(isPresented: $navigating) { JourneyNavigationView(journey: journey) }
        }
    }
    private var itineraryContent: some View {
        VStack(spacing: 16) {
            JourneyCard(journey: journey, title: "Il tuo itinerario")
            Label("Itinerario su orari programmati · apri la corsa per gli aggiornamenti", systemImage: "calendar.badge.clock").font(.caption).foregroundStyle(.secondary)
            ForEach(Array(journey.legs.enumerated()), id: \.element.id) { index, leg in
                if index > 0 {
                    let previous = journey.legs[index-1]
                    let wait = Int(leg.departure.timeIntervalSince(previous.arrival)/60)
                    if wait > 0 { Label("Attendi circa \(wait) min", systemImage: "clock").font(.subheadline).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading).padding(.leading, 42) }
                }
                if leg.kind == .bus || (leg.walk?.seconds ?? 0) > 0 { LegRow(leg: leg) }
            }
            HStack { Image(systemName: "flag.checkered").foregroundStyle(Color.brand); Text("Arrivo a \(journey.legs.last?.to.name ?? "destinazione")").font(.headline); Spacer(); Text(journey.arrival, style: .time).bold() }
                .padding().background(Color.brand.opacity(0.08), in: RoundedRectangle(cornerRadius: 16))
            if journey.buses.contains(where: { $0.points.isEmpty }) {
                Text("Per alcune corse il GTFS non fornisce il tracciato: la mappa mostra le fermate reali, senza inventare il percorso stradale.").font(.caption).foregroundStyle(.secondary)
            }
            if let notice { Text(notice).font(.footnote).foregroundStyle(.secondary) }
            Button { Task { await reminder() } } label: { Label("Ricordami quando partire", systemImage: "bell") }.buttonStyle(.bordered)
        }
    }
    private func reminder() async {
        do {
            let center = UNUserNotificationCenter.current()
            guard try await center.requestAuthorization(options: [.alert, .sound]) else { notice = "Notifiche non autorizzate."; return }
            let seconds = journey.departure.timeIntervalSinceNow - 60
            guard seconds >= 1 else { notice = "È già ora di partire."; return }
            let content = UNMutableNotificationContent()
            content.title = "È ora di partire"
            content.body = "Il tuo viaggio verso \(journey.legs.last?.to.name ?? "destinazione") sta per iniziare. Orari programmati: controlla eventuali avvisi."
            content.sound = .default
            try await center.add(UNNotificationRequest(identifier: "TrentoMove-departure", content: content, trigger: UNTimeIntervalNotificationTrigger(timeInterval: seconds, repeats: false)))
            notice = "Promemoria impostato un minuto prima della partenza."
        } catch { notice = "Non è stato possibile impostare il promemoria." }
    }
}
struct LegRow: View {
    @EnvironmentObject private var model: AppModel
    let leg: Leg
    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: leg.kind == .bus ? "bus.fill" : "figure.walk").frame(width: 30, height: 30).foregroundStyle(leg.kind == .bus ? Color.brand : .secondary)
            VStack(alignment: .leading, spacing: 9) {
                if leg.kind == .bus {
                    HStack { if let route = leg.route { RouteBadge(route: route) }; Text("Verso \(leg.headsign ?? leg.to.name)").font(.headline) }
                    Text("Sali a \(leg.from.name)").font(.subheadline.weight(.semibold))
                    Text("Palina \(leg.stops.first?.code ?? "")").font(.caption).foregroundStyle(.secondary)
                    if let next = leg.stops.dropFirst().first { Text("Dopo la salita: \(next.name)").font(.caption).foregroundStyle(.secondary) }
                    HStack { Text(leg.departure, style: .time); Text("→"); Text(leg.arrival, style: .time) }.font(.subheadline.monospacedDigit())
                    if let run = occurrence {
                        NavigationLink { TripTimetableView(run: run, selectedSequence: boardingSequence(run)) } label: { Label("Orario completo e aggiornamenti", systemImage: "clock.arrow.circlepath") }.font(.subheadline)
                    }
                    DisclosureGroup("\(max(0, leg.stops.count-1)) fermate · scendi a \(leg.to.name)") {
                        ForEach(Array(leg.stops.enumerated()), id: \.offset) { index, stop in
                            HStack { Circle().frame(width: 5); Text(stop.name); Spacer(); if index == leg.stops.count-1 { Image(systemName: "arrow.down.circle.fill") } }.font(.caption).padding(.vertical, 4)
                        }
                    }.font(.subheadline)
                } else {
                    Text("Cammina fino a \(leg.to.name)").font(.headline)
                    Text("\(Int(leg.walk?.meters ?? 0)) m · \(Int(ceil(Double(leg.walk?.seconds ?? 0)/60))) min").font(.subheadline).foregroundStyle(.secondary)
                    Button("Apri indicazioni a piedi") {
                        let from = MKMapItem(placemark: MKPlacemark(coordinate: leg.from.coordinate.cl)), to = MKMapItem(placemark: MKPlacemark(coordinate: leg.to.coordinate.cl))
                        from.name = leg.from.name; to.name = leg.to.name
                        MKMapItem.openMaps(with: [from,to], launchOptions: [MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeWalking])
                    }.font(.caption)
                }
            }.frame(maxWidth: .infinity, alignment: .leading)
        }.padding(16).background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18))
    }
    private var occurrence: TripOccurrence? {
        guard let feed = model.feed, let id = leg.tripID else { return nil }
        return Timetable.occurrences(feed: feed, at: leg.departure, routeID: leg.route?.id, horizon: 0).first { $0.id == id }
    }
    private func boardingSequence(_ run: TripOccurrence) -> Int? {
        run.trip.times.first { $0.stopID == leg.from.stopID && abs(run.scheduled($0, departure: true).timeIntervalSince(leg.departure)) < 1 }?.sequence
    }
}

enum JourneyPhase { case walking, waiting, riding, finished }
struct JourneyNavigationView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let journey: Journey
    @State private var index = 0
    @State private var phase = JourneyPhase.walking
    init(journey: Journey) {
        self.journey = journey
        let first = journey.legs.first { $0.kind == .bus || ($0.walk?.seconds ?? 0) > 0 }
        _phase = State(initialValue: first?.kind == .bus ? .waiting : .walking)
    }
    private var legs: [Leg] { journey.legs.filter { $0.kind == .bus || ($0.walk?.seconds ?? 0) > 0 } }
    private var current: Leg? { index < legs.count ? legs[index] : nil }
    var body: some View {
        NavigationStack {
            Group {
                if let leg = current, let run = currentRun, phase == .waiting || phase == .riding {
                    TripTimetableView(run: run, selectedSequence: boardingSequence(run, leg: leg))
                        .id(run.id)
                        .safeAreaInset(edge: .bottom) { journeyControls(leg).padding(.horizontal, 16).padding(.vertical, 8).background(.regularMaterial) }
                } else {
            GeometryReader { geometry in
                let wide = geometry.size.width > geometry.size.height
                let layout = wide ? AnyLayout(HStackLayout(spacing: 0)) : AnyLayout(VStackLayout(spacing: 0))
                layout {
                    JourneyMap(journey: journey)
                        .frame(width: wide ? geometry.size.width * 0.46 : nil,
                               height: wide ? nil : geometry.size.height * 0.38)
                    ScrollView { instructions.padding(wide ? 16 : 20) }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(.regularMaterial)
                }
            }
                }
            }
            .navigationTitle("In viaggio").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Interrompi") { dismiss() } } }
        }
    }
    private var currentRun: TripOccurrence? {
        guard let feed = model.feed, let leg = current, let id = leg.tripID else { return nil }
        return Timetable.occurrences(feed: feed, at: leg.departure, routeID: leg.route?.id, horizon: 0).first { $0.id == id }
    }
    private func boardingSequence(_ run: TripOccurrence, leg: Leg) -> Int? {
        run.trip.times.first { $0.stopID == leg.from.stopID && abs(run.scheduled($0, departure: true).timeIntervalSince(leg.departure)) < 1 }?.sequence
    }
    private func journeyControls(_ leg: Leg) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) { journeyHint(leg); Spacer(minLength: 0); journeyButton }
            VStack(alignment: .leading, spacing: 8) { journeyHint(leg); journeyButton }
        }
    }
    private func journeyHint(_ leg: Leg) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(phase == .waiting ? "Aspetta a \(leg.from.name)" : "Scendi a \(leg.to.name)").font(.subheadline.weight(.semibold))
            Text(phase == .waiting ? "Il mirino riporta alla tua fermata" : "Conferma quando sei sceso").font(.caption2).foregroundStyle(.secondary)
        }.fixedSize(horizontal: false, vertical: true)
    }
    private var journeyButton: some View {
        Button {
            if phase == .waiting { phase = .riding } else { advance() }
        } label: { Text(phase == .waiting ? "Sono salito" : "Sono sceso").fontWeight(.semibold).fixedSize() }
        .buttonStyle(.borderedProminent).controlSize(.large)
    }
    private var instructions: some View {
        VStack(alignment: .leading, spacing: 18) {
            if let leg = current, phase != .finished {
                Text(phase == .riding ? "A bordo" : (phase == .waiting ? "Aspetta il bus" : "Raggiungi la fermata o la destinazione")).font(.title2.bold())
                LegRow(leg: leg)
                if phase == .waiting { Text("Verifica numero e capolinea sul mezzo prima di salire.").font(.subheadline).foregroundStyle(.secondary) }
                if phase == .riding { Text("Scendi a \(leg.to.name). Apri gli aggiornamenti della corsa per verificare la posizione stimata del bus.").font(.subheadline).foregroundStyle(.secondary) }
                Button {
                    if phase == .waiting { phase = .riding }
                    else { advance() }
                } label: { Text(phase == .riding ? "Sono sceso" : (phase == .waiting ? "Sono salito" : "Sono arrivato")).fontWeight(.semibold).frame(maxWidth: .infinity).padding(10) }.buttonStyle(.borderedProminent)
            } else {
                Label("Sei arrivato", systemImage: "checkmark.circle.fill").font(.title.bold()).foregroundStyle(Color.brand)
                Button("Termina viaggio") { dismiss() }.buttonStyle(.borderedProminent)
            }
            Text("Avanzamento manuale · orari programmati").font(.caption).foregroundStyle(.secondary)
        }
    }
    private func advance() {
        index += 1
        if current == nil { phase = .finished } else { phase = current?.kind == .bus ? .waiting : .walking }
    }
}
