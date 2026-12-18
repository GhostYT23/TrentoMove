import Foundation
import SwiftUI
import TransitCore

@MainActor final class RealtimeStore: ObservableObject {
    @Published private(set) var configuration: RealtimePreferences
    private var session = URLSession(configuration: .ephemeral)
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
        do {
            configuration = try RealtimePreferences.load(from: file)
        } catch {
            configuration = RealtimePreferences(enabled: false)
            message = "Non riesco a leggere le preferenze. Riattiva gli aggiornamenti per riprovare."
        }
    }

    func setEnabled(_ enabled: Bool) throws {
        let value = RealtimePreferences(enabled: enabled)
        try value.save(to: file)
        configuration = value
        message = nil
        resetUpdates()
    }

    func invalidateFeed() {
        trackedRuns = []
        resetUpdates()
    }

    private func resetUpdates() {
        session.invalidateAndCancel()
        session = URLSession(configuration: .ephemeral)
        generation = UUID()
        snapshot = nil
        vehicleSnapshot = nil
        identities = nil
        arrivals = ArrivalHistory()
        if configuration.enabled { message = nil }
        lastAttempt = nil
        lastPositionAttempt = nil
        loading = false
        refreshingPosition = false
    }

    func refresh(feed: Feed?, force: Bool = false) async {
        guard let feed, configuration.enabled, !loading,
              (force || (lastAttempt.map({ Date().timeIntervalSince($0) >= 35 }) ?? true)) else { return }
        let token = generation
        loading = true
        lastAttempt = Date()
        defer {
            if token == generation {
                loading = false
                if Task.isCancelled && snapshot == nil { lastAttempt = nil }
            }
        }
        let request = BusOneEndpoint.updates.request(version: AppInfo.version)
        do {
            let mapped = try await catalog.load(local: feed, session: session)
            guard token == generation, !Task.isCancelled else { return }
            identities = mapped
            lastPositionAttempt = Date()
            let activeSession = session
            async let positions = loadVehiclePositions(session: activeSession)
            let (data, response) = try await session.data(for: request)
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
        guard configuration.enabled, !loading, !refreshingPosition,
              snapshot != nil, run.departure <= now, now <= run.arrival.addingTimeInterval(7200),
              lastPositionAttempt.map({ now.timeIntervalSince($0) >= 10 }) ?? true else { return }
        let token = generation
        lastPositionAttempt = now
        refreshingPosition = true
        defer { if token == generation { refreshingPosition = false } }
        guard let latest = await loadVehiclePositions(session: session),
              token == generation, !Task.isCancelled, !loading, lastPositionAttempt == now,
              let stamp = latest.timestamp, stamp >= (vehicleSnapshot?.timestamp ?? .distantPast) else { return }
        vehicleSnapshot = latest
    }
    private func loadVehiclePositions(session: URLSession) async -> VehiclePositionSnapshot? {
        let request = BusOneEndpoint.positions.request(version: AppInfo.version)
        do {
            let (data, response) = try await session.data(for: request)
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
    @State private var error: String?

    private var enabled: Binding<Bool> {
        Binding(get: { realtime.configuration.enabled }, set: { value in
            do {
                try realtime.setEnabled(value)
                error = nil
                if value { Task { await realtime.refresh(feed: model.feed) } }
            } catch { self.error = "Impossibile salvare la modifica. Riprova." }
        })
    }

    var body: some View {
        Form {
            Section {
                Toggle("Aggiornamenti BusOne", isOn: enabled)
                if let error { Text(error).foregroundStyle(.orange) }
                if let message = realtime.message {
                    Label(message, systemImage: "exclamationmark.circle").foregroundStyle(.secondary)
                }
                if realtime.configuration.enabled {
                    if realtime.loading {
                        ProgressView("Aggiorno le previsioni…")
                    } else {
                        if let stamp = realtime.snapshot?.timestamp {
                            LabeledContent("Ultimo dato", value: stamp.formatted(date: .abbreviated, time: .standard))
                        }
                        Button("Aggiorna ora") {
                            Task { await realtime.refresh(feed: model.feed, force: true) }
                        }.disabled(model.feed == nil)
                    }
                }
            } footer: {
                Text("Quando consulti le corse, l’app scarica i dati della rete e abbina le fermate sul dispositivo. BusOne riceve il contatto pubblico del progetto. Non servono email o account.")
            }
            Section("Come leggere i dati") {
                Text("Le previsioni si aggiornano circa ogni 40 secondi. Il primo utilizzo richiede il download del catalogo, anche su rete mobile.")
                Text("Nella corsa attiva il punto indica una posizione simulata, aggiornata circa ogni 10 secondi. Può sparire se i dati sono vecchi o incerti.")
                Text("Percorsi e coincidenze usano gli orari programmati. Controlla il dettaglio della corsa prima di partire.")
            }.font(.footnote)
            Section("Fonti") {
                Link("BusOne", destination: URL(string: "https://busone.app")!)
                Link("Condizioni e copertura", destination: URL(string: "https://proxy.busone.app/trentino/")!)
                Text("Fonte originale Trentino Trasporti S.p.A. · Geometrie derivate © OpenStreetMap contributors.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }.navigationTitle("Tempo reale").navigationBarTitleDisplayMode(.inline)
    }
}
