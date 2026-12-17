import Foundation
import SwiftUI
import TransitCore

@MainActor final class RealtimeStore: ObservableObject {
    struct Configuration: Codable, Equatable {
        var enabled = false
        var contact = ""
        var valid: Bool {
            let parts = contact.split(separator: "@", omittingEmptySubsequences: false)
            return contact.count <= 200 && parts.count == 2 && !parts[0].isEmpty && parts[1].contains(".") &&
                contact.unicodeScalars.allSatisfy { $0.value > 32 && $0.value < 127 }
        }
    }
    @Published private(set) var configuration = Configuration()
    @Published private(set) var snapshot: RealtimeSnapshot?
    @Published private(set) var vehicleSnapshot: VehiclePositionSnapshot?
    @Published private(set) var message: String?
    @Published private(set) var loading = false
    private var lastAttempt: Date?
    private var lastPositionAttempt: Date?
    private var refreshingPosition = false
    private var generation = UUID()
    private let catalog = RealtimeCatalog()
    private var identities: RealtimeIdentityIndex?
    private var arrivals = ArrivalHistory()
    private var trackedRuns: [TripOccurrence] = []
    private let file: URL
    init() {
        file = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("TrentoMove/realtime.json")
        if let data = try? Data(contentsOf: file), let saved = try? JSONDecoder().decode(Configuration.self, from: data) {
            configuration = saved
        }
    }
    func save(_ value: Configuration) throws {
        guard !value.enabled || value.valid else { throw TransitError.invalid("Inserisci un indirizzo email valido per identificare le richieste a BusOne.") }
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(value).write(to: file, options: .atomic)
        configuration = value; generation = UUID(); snapshot = nil; vehicleSnapshot = nil; identities = nil; arrivals = ArrivalHistory(); message = nil; lastAttempt = nil
    }
    func invalidateFeed() { generation = UUID(); snapshot = nil; vehicleSnapshot = nil; identities = nil; arrivals = ArrivalHistory(); trackedRuns = []; lastAttempt = nil }
    func refresh(feed: Feed?, force: Bool = false) async {
        guard configuration.enabled, configuration.valid, !loading,
              (force || (lastAttempt.map({ Date().timeIntervalSince($0) >= 35 }) ?? true)) else { return }
        let token = generation
        loading = true; lastAttempt = Date(); defer { loading = false }
        var request = URLRequest(url: URL(string: "https://proxy.busone.app/trentino/gtfs-rt/trip-updates.json")!, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        request.setValue("TrentoMove/0.4.4 personal; \(configuration.contact)", forHTTPHeaderField: "X-BusOne-Client")
        request.setValue("personal", forHTTPHeaderField: "X-BusOne-Use")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        do {
            if let feed {
                let mapped = try await catalog.load(local: feed, contact: configuration.contact)
                guard token == generation, !Task.isCancelled else { return }
                identities = mapped
            }
            lastPositionAttempt = Date()
            async let positions = loadVehiclePositions(contact: configuration.contact)
            let (data, response) = try await URLSession.shared.data(for: request)
            try Task.checkCancellation()
            guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
                throw TransitError.invalid("Realtime non disponibile\((response as? HTTPURLResponse).map { " (HTTP \($0.statusCode))" } ?? "").")
            }
            guard data.count < 20_000_000 else { throw TransitError.invalid("Risposta realtime troppo grande.") }
            let parsed = try await Task.detached(priority: .utility) { try RealtimeSnapshot(data: data, arrivalPolicy: .busOneObservedHistory) }.value
            guard token == generation, !Task.isCancelled else { return }
            let vehicles = await positions
            guard token == generation, !Task.isCancelled else { return }
            snapshot = parsed; vehicleSnapshot = vehicles; message = nil
            captureArrivals(now: Date())
        } catch {
            guard token == generation, !Task.isCancelled else { return }
            snapshot = nil; vehicleSnapshot = nil; message = "\(error.localizedDescription) Gli orari programmati restano consultabili."
        }
    }
    func estimate(_ run: TripOccurrence, _ stop: StopTime, departure requestedDeparture: Bool? = nil, now: Date) -> LiveEstimate? {
        guard configuration.enabled else { return nil }
        // Require a full static crosswalk before applying independently namespaced RT IDs.
        guard let identity = identities?.identity(for: run) else { return nil }
        let departure = requestedDeparture ?? run.isOrigin(stop)
        let live = snapshot?.estimate(for: run, at: stop, departure: departure, now: now, identity: identity)
        if departure { return live }
        if let live, [.cancelled, .skipped, .unmatched].contains(live.state) { return live }
        return live?.actualArrival != nil ? live : (arrivals.arrival(run: run, time: stop) ?? live)
    }
    func track(_ run: TripOccurrence) {
        trackedRuns.removeAll { $0.id == run.id }
        trackedRuns.append(run)
        if trackedRuns.count > 32 { trackedRuns.removeFirst(trackedRuns.count - 32) }
        arrivals.retain(runIDs: Set(trackedRuns.map(\.id)))
        captureArrivals(now: Date())
    }
    private func captureArrivals(now: Date) {
        guard let snapshot else { return }
        for run in trackedRuns {
            guard let identity = identities?.identity(for: run) else { continue }
            for time in run.trip.times.dropFirst() {
                arrivals.ingest(snapshot.estimate(for: run, at: time, now: now, identity: identity), run: run, time: time)
            }
        }
    }
    // On the trip screen the simulated positions can advance between
    // operational updates. Keep the two refresh intervals independent.
    func refreshPosition(for run: TripOccurrence) async {
        let now = Date()
        guard configuration.enabled, configuration.valid, !loading, !refreshingPosition,
              snapshot != nil, run.departure <= now, now <= run.arrival.addingTimeInterval(7200),
              lastPositionAttempt.map({ now.timeIntervalSince($0) >= 10 }) ?? true else { return }
        let token = generation
        lastPositionAttempt = now
        refreshingPosition = true
        defer { refreshingPosition = false }
        guard let latest = await loadVehiclePositions(contact: configuration.contact),
              token == generation, !Task.isCancelled, !loading, lastPositionAttempt == now,
              let stamp = latest.timestamp, stamp >= (vehicleSnapshot?.timestamp ?? .distantPast) else { return }
        vehicleSnapshot = latest
    }
    private func loadVehiclePositions(contact: String) async -> VehiclePositionSnapshot? {
        var request = URLRequest(url: URL(string: "https://proxy.busone.app/trentino/gtfs-rt/vehicle-positions.json")!, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        request.setValue("TrentoMove/0.4.4 personal; \(contact)", forHTTPHeaderField: "X-BusOne-Client")
        request.setValue("personal", forHTTPHeaderField: "X-BusOne-Use")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            try Task.checkCancellation()
            guard (response as? HTTPURLResponse)?.statusCode == 200, data.count < 20_000_000 else { return nil }
            return try await Task.detached(priority: .utility) { try VehiclePositionSnapshot(data: data) }.value
        } catch { return nil } // The timetable stays available if this optional feed fails.
    }
    func tripDelay(_ run: TripOccurrence, at date: Date) -> Int? {
        guard configuration.enabled, let identity = identities?.identity(for: run) else { return nil }
        return snapshot?.tripDelay(for: run, now: date, identity: identity)
    }
    func progress(_ run: TripOccurrence, at date: Date, feed: Feed? = nil) -> TripProgress? {
        guard configuration.enabled, let identity = identities?.identity(for: run) else { return nil }
        return vehicleSnapshot?.progress(for: run, identity: identity, now: date, updates: snapshot, feed: feed)
    }
    func latestArrival(_ run: TripOccurrence, at date: Date) -> (time: StopTime, estimate: LiveEstimate)? {
        guard configuration.enabled, run.departure <= date.addingTimeInterval(3600),
              run.arrival >= date.addingTimeInterval(-7200) else { return nil }
        for time in run.trip.times.dropFirst().reversed() {
            if let value = estimate(run, time, now: date), value.actualArrival != nil { return (time, value) }
        }
        return nil
    }
    func referenceStop(_ run: TripOccurrence, at date: Date) -> StopTime? {
        if let position = progress(run, at: date),
           let stop = run.trip.times.first(where: { $0.sequence == position.sequence }) { return stop }
        return run.trip.times.first { time in
            let value = estimate(run, time, now: date)
            if value?.state == .skipped { return false }
            return (value?.predicted ?? run.displayTime(time)) >= date
        } ?? run.trip.times.last
    }
    var unavailableLabel: String {
        if !configuration.enabled { return "Live non attivato" }
        if loading && snapshot == nil { return "Aggiornamento…" }
        if snapshot != nil { return "Corsa non associata" }
        return message == nil ? "Nessun dato live" : "Live non disponibile"
    }
}

struct RealtimeSettingsView: View {
    @EnvironmentObject private var realtime: RealtimeStore
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var draft = RealtimeStore.Configuration()
    @State private var error: String?
    var body: some View {
        Form {
            Section("Aggiornamenti delle corse") {
                Toggle("Attiva BusOne per uso personale", isOn: $draft.enabled)
                TextField("Email di contatto", text: $draft.contact).textContentType(.emailAddress).keyboardType(.emailAddress).textInputAutocapitalization(.never).autocorrectionDisabled()
                Text("BusOne richiede un contatto del client. Attivando il servizio, questa email viene inviata a BusOne con ogni richiesta. Nessun account e nessuna chiave API.").font(.caption).foregroundStyle(.secondary)
            }
            Section {
                Text("Le previsioni vengono aggiornate circa ogni 40 secondi. Nel dettaglio di una corsa attiva la posizione stimata si aggiorna circa ogni 10 secondi. Il primo avvio scarica anche il catalogo BusOne per associare correttamente le corse. I dati più vecchi di 5 minuti sono segnalati come non aggiornati.")
                Text("Il punto luminoso della timeline usa le VehiclePositions BusOne: sono posizioni simulate, indicate come stimate. Non sono un rilevamento GPS. Senza dati recenti o con una corsa non associabile, il punto resta spento.")
                Text("Gli itinerari e le coincidenze continuano a usare gli orari programmati: controlla gli aggiornamenti prima di partire.")
                Link("Fonte, condizioni e copertura BusOne", destination: URL(string: "https://proxy.busone.app/trentino/")!)
            }.font(.footnote)
            if let error { Text(error).foregroundStyle(.orange) }
            Button("Salva") {
                draft.contact = draft.contact.trimmingCharacters(in: .whitespacesAndNewlines)
                do {
                    try realtime.save(draft)
                    Task { await realtime.refresh(feed: model.feed) }
                    dismiss()
                } catch { self.error = error.localizedDescription }
            }.disabled(draft.enabled && !draft.valid)
        }.navigationTitle("Tempo reale").navigationBarTitleDisplayMode(.inline)
            .onAppear { draft = realtime.configuration }
    }
}
