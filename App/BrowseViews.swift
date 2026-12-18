import SwiftUI
import SwiftData
import MapKit
import TransitCore

struct LinesView: View {
    @EnvironmentObject private var model: AppModel
    @State private var query = ""
    var body: some View {
        NavigationStack {
            List {
                if let feed = model.feed {
                    Section("Autobus urbani · \(feed.routes.count) linee") {
                        ForEach(feed.routes.values.filter { query.isEmpty || $0.shortName.searchKey.contains(query.searchKey) || $0.longName.searchKey.contains(query.searchKey) }
                            .sorted { $0.shortName.localizedStandardCompare($1.shortName) == .orderedAscending }) { route in
                                NavigationLink { LineDetailView(route: route) } label: {
                                    HStack(spacing: 14) { RouteBadge(route: route); Text(route.longName).font(.subheadline).padding(.vertical, 5) }
                                }
                            }
                    }
                } else { ContentUnavailableView("Orari non disponibili", systemImage: "bus", description: Text("Carica gli orari dalla schermata Esplora.")) }
            }.navigationTitle("Linee").searchable(text: $query, prompt: "Numero o destinazione")
        }
    }
}
struct LineDetailView: View {
    let route: Route
    var body: some View { LineTimetableView(route: route) }
}
struct StopDetailView: View {
    @Environment(\.dismiss) private var dismiss
    let stop: Stop
    var body: some View {
        NavigationStack {
            StopDetailContent(stop: stop)
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Chiudi") { dismiss() } } }
        }
    }
}
struct StopDetailContent: View {
    @EnvironmentObject private var realtime: RealtimeStore
    @Environment(\.scenePhase) private var scenePhase
    @State private var now = Date()
    @EnvironmentObject private var model: AppModel
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query private var saved: [SavedPlace]
    let stop: Stop
    var routeID: String? = nil
    @State private var date = Date()
    @State private var departures: [StopDeparture] = []
    @State private var followsNow = true
    private var arrivals: [BoardArrival] {
        Array(ArrivalBoard.select(departures, at: followsNow ? now : date, live: followsNow) { run, time in
            realtime.estimate(run, time, now: now)
        }.prefix(50))
    }
    private var selectedDate: Binding<Date> {
        Binding(get: { date }, set: { date = $0; followsNow = false })
    }
    @State private var error: String?
    var body: some View {
        List {
            Section {
                StableMapSurface { Map { Marker(stop.name, coordinate: stop.coordinate.cl).tint(Color.brand) } }.frame(height: 180).listRowInsets(EdgeInsets())
                StopIdentityLabel(stop: stop)
                HStack {
                    Button("Parti da qui") { model.from = stop.place; dismiss() }.buttonStyle(.bordered)
                    Button("Arriva qui") { model.to = stop.place; dismiss() }.buttonStyle(.bordered)
                }
                Button { favorite() } label: { Label(isFavorite ? "Rimuovi dai preferiti" : "Salva fermata", systemImage: isFavorite ? "star.fill" : "star") }
            }
            StopDirectionsSection(stop: stop, routeID: routeID)
            Section {
                DatePicker("Quando", selection: selectedDate)
                if !followsNow { Button("Torna ad adesso") { followsNow = true; date = Date() } }
                RealtimeNotice()
            }
            Section {
                if model.feed?.covers(date) == false { Text("Data fuori dalla validità degli orari.").foregroundStyle(.orange) }
                else if arrivals.isEmpty { ContentUnavailableView("Nessun arrivo", systemImage: "bus", description: Text("Prova un altro orario o una direzione diversa.")) }
                ForEach(arrivals) { item in
                    NavigationLink { TripTimetableView(run: item.departure.occurrence, selectedSequence: item.departure.time.sequence) } label: {
                        ArrivalBoardRow(item: item, now: now, live: followsNow)
                    }
                }
            } header: {
                Text(followsNow ? "In arrivo · adesso" : "Arrivi programmati")
            } footer: {
                Text("L’orario stimato dipende dai dati disponibili della singola corsa. Un trattino indica che la stima non è disponibile.")
            }
            if let error { Text(error).foregroundStyle(.orange) }
        }.navigationTitle(stop.name).navigationBarTitleDisplayMode(.inline)
            .task(id: date) { await updateDepartures() }
            .refreshable { await realtime.refresh(feed: model.feed, force: true); now = Date(); if followsNow { date = now }; await updateDepartures() }
            .task(id: scenePhase) {
                guard scenePhase == .active else { return }
                while !Task.isCancelled {
                    if followsNow { await realtime.refresh(feed: model.feed) }
                    now = Date()
                    if followsNow { date = now }
                    do { try await Task.sleep(for: .seconds(10)) } catch { return }
                }
            }
    }
    private var isFavorite: Bool { saved.first { $0.placeID == stop.place.id }?.favorite == true }
    private func favorite() {
        if let existing = saved.first(where: { $0.placeID == stop.place.id }) { existing.favorite.toggle() }
        else { context.insert(SavedPlace(stop.place, favorite: true)) }
        do { try context.save() } catch { self.error = "Impossibile salvare la fermata." }
    }
    private func updateDepartures() async {
        guard let feed = model.feed, feed.covers(date) else { departures = []; return }
        let selection = date, follow = followsNow
        let at = follow ? selection.addingTimeInterval(-7200) : selection, id = stop.id, routeFilter = routeID
        let horizon: TimeInterval = follow ? 93600 : 86400
        let result = await Task.detached {
            Timetable.departures(feed: feed, stopID: id, at: at, routeID: routeFilter, horizon: horizon)
        }.value
        if !Task.isCancelled && date == selection && followsNow == follow { departures = result }
    }
}
struct SavedView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.modelContext) private var context
    @Query(sort: \SavedPlace.usedAt, order: .reverse) private var places: [SavedPlace]
    @State private var notice: String?
    var body: some View {
        NavigationStack {
            List {
                if places.isEmpty { ContentUnavailableView("I tuoi posti, a portata di mano", systemImage: "bookmark", description: Text("Cerca un percorso o salva una fermata. Troverai qui preferiti e ricerche recenti.")) }
                Section("Preferiti") { ForEach(places.filter(\.favorite)) { saved in row(saved) } }
                Section("Recenti") { ForEach(places.filter { !$0.favorite }.prefix(30)) { saved in row(saved) } }
                if !places.isEmpty {
                    Button("Cancella cronologia", role: .destructive) {
                        for place in places where !place.favorite { context.delete(place) }
                        persist()
                    }
                }
                if let notice { Text(notice).font(.footnote).foregroundStyle(.secondary) }
            }.navigationTitle("Salvati")
        }
    }
    private func row(_ saved: SavedPlace) -> some View {
        HStack {
            Button {
                model.to = saved.place; saved.usedAt = Date(); persist(); notice = "Destinazione impostata. Apri Esplora per cercare il percorso."
            } label: { Label { EndpointLabel(place: saved.place, placeholder: saved.name).foregroundStyle(.primary) } icon: { Image(systemName: saved.stopID == nil ? "mappin" : "bus") } }
            Spacer()
            Button { saved.favorite.toggle(); persist() } label: { Image(systemName: saved.favorite ? "star.fill" : "star").frame(width: 44, height: 44) }.buttonStyle(.borderless).accessibilityLabel(saved.favorite ? "Rimuovi dai preferiti" : "Aggiungi ai preferiti")
        }.swipeActions { Button("Elimina", role: .destructive) { context.delete(saved); persist() } }
    }
    private func persist() { do { try context.save() } catch { notice = "Impossibile salvare le modifiche." } }
}
struct SettingsView: View {
    @EnvironmentObject private var realtime: RealtimeStore
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            Form {
                Section("Il tuo percorso") {
                    Picker("Camminata totale massima", selection: $model.maxWalking) {
                        Text("5 minuti").tag(300); Text("10 minuti").tag(600); Text("15 minuti").tag(900); Text("25 minuti").tag(1500)
                    }
                    Picker("Cambi massimi", selection: $model.maxChanges) { Text("Nessun cambio").tag(0); Text("1 cambio").tag(1); Text("2 cambi").tag(2) }
                    Picker("Margine di coincidenza", selection: $model.transferBuffer) { Text("2 minuti").tag(120); Text("3 minuti").tag(180); Text("4 minuti").tag(240) }
                    Text("I tempi a piedi sono verificati su MapKit. Per salire sul primo bus è previsto un minuto di margine.").font(.caption).foregroundStyle(.secondary)
                }
                Section("Orari e connessione") {
                    if let feed = model.feed {
                        LabeledContent("Versione orari", value: feed.version)
                        LabeledContent("Fermate", value: "\(feed.stops.count)")
                        LabeledContent("Corse nel feed", value: "\(feed.trips.count)")
                        if let start = feed.clock.day(feed.start), let end = feed.clock.day(feed.end) {
                            Text("Dal \(start.formatted(date: .abbreviated, time: .omitted)) al \(end.formatted(date: .abbreviated, time: .omitted))").font(.footnote)
                        }
                        Text("Importati: \(feed.importedAt.formatted(date: .abbreviated, time: .shortened))").font(.footnote)
                        ForEach(feed.warnings, id: \.self) { Text($0).font(.caption).foregroundStyle(.orange) }
                    }
                    Button { Task { await model.refresh() } } label: { Label("Aggiorna gli orari", systemImage: "arrow.clockwise") }.disabled(model.loading)
                    if model.loading { ProgressView(model.status) }
                    if let error = model.error { Text(error).foregroundStyle(.orange) }
                    Text("Offline puoi consultare linee e partenze e cercare tra fermate esatte o percorsi pedonali già salvati.").font(.caption).foregroundStyle(.secondary)
                }
                Section("Tempo reale") {
                    NavigationLink { RealtimeSettingsView() } label: {
                        LabeledContent {
                            Text(realtime.configuration.enabled ? "Attivi" : "Disattivati")
                        } label: {
                            Label("Aggiornamenti BusOne", systemImage: "antenna.radiowaves.left.and.right")
                        }
                    }
                    Text("Le previsioni sono facoltative. BusOne riceve il contatto pubblico del progetto e nessun dato sulla tua fermata.").font(.caption).foregroundStyle(.secondary)
                }
                Section("Trento Move") {
                    LabeledContent("Versione app", value: "\(AppInfo.version) (\(AppInfo.build))")
                    Link(destination: AppInfo.project.appendingPathComponent("blob/main/Docs/GUIDA.md")) {
                        Label("Guida e domande frequenti", systemImage: "questionmark.circle")
                    }
                    Link(destination: AppInfo.project.appendingPathComponent("issues/new/choose")) {
                        Label("Segnala un problema o proponi un’idea", systemImage: "bubble.left.and.bubble.right")
                    }
                    Link(destination: AppInfo.project.appendingPathComponent("releases/latest")) {
                        Label("Ultima versione su GitHub", systemImage: "arrow.down.circle")
                    }
                    Text("Le segnalazioni sono pubbliche. Oscura indirizzi, posizione e dati personali negli screenshot.").font(.caption).foregroundStyle(.secondary)
                }
                Section("Fonti e trasparenza") {
                    Link("Dati: Trentino trasporti S.p.A.", destination: URL(string: "https://www.trentinotrasporti.it/en/opendata")!)
                    Link("Licenza dati CC BY 4.0", destination: URL(string: "https://creativecommons.org/licenses/by/4.0/")!)
                    Link("Previsioni e posizioni stimate di BusOne", destination: URL(string: "https://busone.app")!)
                    Link("Avvisi di servizio", destination: URL(string: "https://www.trentinotrasporti.it/avvisi")!)
                    Text("App indipendente, non ufficiale. Dati GTFS filtrati e indicizzati per il servizio urbano di Trento. Mappe e itinerari a piedi: Apple MapKit. Archivio ZIP: ZIPFoundation (MIT).").font(.caption)
                    Text("La ricerca valuta tutte le fermate entro 1,2 km per estremità, fino a 2 cambi e una finestra di 24 ore. Esclude viaggi oltre 3 ore e attese sproporzionate; mostra fino a tre alternative vicine alla migliore. Ultime corse significa arrivo entro le 23:59 della data scelta. Accessibilità completa non verificata.").font(.caption).foregroundStyle(.secondary)
                }
                Section("Privacy") {
                    Link("Dati e privacy", destination: AppInfo.project.appendingPathComponent("blob/main/Docs/PRIVACY.md"))
                    Text("Nessun account o analytics. Preferiti e cronologia restano sul dispositivo. Apple riceve le richieste di ricerca luoghi e percorsi pedonali. La posizione viene richiesta soltanto quando tocchi il relativo pulsante. Nessun tracciamento GPS in background.").font(.footnote)
                }
            }.navigationTitle("Impostazioni").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fine") { dismiss() } } }
        }
    }
}
