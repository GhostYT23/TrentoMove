import SwiftUI
import TransitCore

struct TravelScheduleView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var mode: SearchMode = .now
    @State private var date = Date()
    var body: some View {
        NavigationStack {
            Form {
                Section("Quando vuoi viaggiare?") {
                    Picker("Tipo di ricerca", selection: $mode) {
                        ForEach(SearchMode.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }.pickerStyle(.inline).labelsHidden()
                    if mode == .now { Text("La ricerca usa l’orario corrente al momento della partenza.").foregroundStyle(.secondary) }
                    else {
                        DatePicker("Data", selection: $date, displayedComponents: [.date]).datePickerStyle(.graphical)
                        if mode != .last { DatePicker(mode == .arrive ? "Arriva entro le" : "Parti dalle", selection: $date, displayedComponents: [.hourAndMinute]) }
                        else { Text("Cerca le ultime partenze con arrivo entro le 23:59 del giorno scelto.").font(.footnote).foregroundStyle(.secondary) }
                    }
                }
                if let feed = model.feed { Text("Orari disponibili: \(feed.start) – \(feed.end). Fuso: Italia.").font(.caption).foregroundStyle(.secondary) }
            }.navigationTitle("Programma viaggio").navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Annulla") { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) { Button("Applica") { model.mode = mode; model.date = date; dismiss() } }
                }
        }.onAppear { mode = model.mode; date = model.mode == .now ? Date() : model.date }
    }
}

struct LineTimetableView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var realtime: RealtimeStore
    @Environment(\.scenePhase) private var scenePhase
    let route: Route
    @State private var date = Date()
    @State private var now = Date()
    @State private var followsNow = true
    @State private var direction = ""
    @State private var runs: [TripOccurrence] = []
    private var directions: [String] { Array(Set(runs.map { $0.trip.headsign })).sorted() }
    private var visible: [TripOccurrence] {
        runs.filter { run in
            guard direction.isEmpty || run.trip.headsign == direction else { return false }
            guard followsNow, let last = run.trip.times.last else { return run.arrival >= date }
            let estimate = realtime.estimate(run, last, now: now)
            if let arrival = estimate?.actualArrival { return arrival >= now.addingTimeInterval(-600) }
            return (estimate?.predicted ?? run.arrival) >= now
        }
    }
    var body: some View {
        List {
            Section {
                HStack(spacing: 14) { RouteBadge(route: route); Text(route.longName).font(.headline) }.padding(.vertical, 6)
                DatePicker("Quando", selection: Binding(get: { date }, set: { date = $0; followsNow = false }))
                if !followsNow { Button("Torna ad adesso") { followsNow = true; date = Date() } }
                Picker("Direzione", selection: $direction) {
                    Text("Tutte le direzioni").tag("")
                    ForEach(directions, id: \.self) { Text($0).tag($0) }
                }
                RealtimeNotice()
            }
            Section(followsNow ? "Corse attuali e in partenza" : "Corse programmate") {
                if model.feed?.covers(date) == false { Text("Data fuori dalla validità degli orari.").foregroundStyle(.orange) }
                else if visible.isEmpty { ContentUnavailableView("Nessuna corsa", systemImage: "bus", description: Text("Cambia data o direzione.")) }
                ForEach(visible) { run in
                    NavigationLink { TripTimetableView(run: run) } label: {
                        RunPreviewRow(run: run, at: followsNow ? now : date, live: followsNow)
                    }
                }
            }
        }.navigationTitle("Linea \(route.shortName)").navigationBarTitleDisplayMode(.inline)
            .task(id: date) { await loadRuns() }
            .refreshable { await realtime.refresh(feed: model.feed, force: true); now = Date(); if followsNow { date = now }; await loadRuns() }
            .task(id: scenePhase) {
                guard scenePhase == .active else { return }
                while !Task.isCancelled {
                    if followsNow { await realtime.refresh(feed: model.feed) }
                    now = Date(); if followsNow { date = now }
                    do { try await Task.sleep(for: .seconds(10)) } catch { return }
                }
            }
    }
    private func loadRuns() async {
        guard let feed = model.feed else { return }
        let selection = date, follow = followsNow
        let at = follow ? selection.addingTimeInterval(-7200) : selection, id = route.id
        let horizon: TimeInterval = follow ? 93600 : 86400
        let result = await Task.detached { Timetable.occurrences(feed: feed, at: at, routeID: id, horizon: horizon) }.value
        if !Task.isCancelled && date == selection && followsNow == follow { runs = result; if !directions.contains(direction) { direction = "" } }
    }
}

struct RunPreviewRow: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var realtime: RealtimeStore
    let run: TripOccurrence
    let at: Date
    let live: Bool
    private var shouldTrack: Bool { live && run.departure <= at.addingTimeInterval(3600) && run.arrival >= at.addingTimeInterval(-7200) }
    private var time: StopTime? {
        if live { return realtime.referenceStop(run, at: at) }
        return run.trip.times.first { run.displayTime($0) >= at } ?? run.trip.times.first
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text("Verso \(run.trip.headsign)").font(.headline).foregroundStyle(.primary)
            HStack(spacing: 5) {
                Text(run.departure, format: .dateTime.hour().minute()); Text("→"); Text(run.arrival, format: .dateTime.hour().minute())
                Spacer()
                Text(run.departure, format: .dateTime.day().month())
            }.font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            if live, shouldTrack, let delay = realtime.tripDelay(run, at: at) {
                TripDelayLabel(seconds: delay)
            }
            if live, let last = realtime.latestArrival(run, at: at) {
                Text("Ultimo passaggio a \(model.feed?.stops[last.time.stopID]?.name ?? last.time.stopID)")
                    .font(.caption).foregroundStyle(.secondary)
                ArrivalReceipt(scheduled: run.scheduled(last.time), estimate: last.estimate, compact: true)
                if let time, time.sequence > last.time.sequence {
                    let next = realtime.estimate(run, time, now: at)?.predicted ?? run.scheduled(time)
                    Text("Prossimo: \(model.feed?.stops[time.stopID]?.name ?? time.stopID) · \(next.formatted(.dateTime.hour().minute())) \(realtime.estimate(run, time, now: at)?.predicted == nil ? "da orario" : "stimato")")
                        .font(.caption2).foregroundStyle(.secondary)
                }
            } else if let time {
                let estimate = live ? realtime.estimate(run, time, now: at) : nil
                let name = model.feed?.stops[time.stopID]?.name ?? time.stopID
                Text(run.isOrigin(time) ? "Partenza da \(name)" : "Arrivo a \(name)").font(.caption).foregroundStyle(.secondary)
                TimetableSummary(scheduled: run.displayTime(time), estimate: estimate, fallback: live ? realtime.unavailableLabel : "Orario programmato")
            }
        }.padding(.vertical, 8)
            .task(id: shouldTrack) { if shouldTrack { realtime.track(run) } }
    }
}

struct TripDelayLabel: View {
    let seconds: Int
    var body: some View {
        Text(LiveEstimate.tripDelayLabel(seconds))
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(seconds > 0 ? Color.orange : (seconds < 0 ? Color.blue : Color.brand))
    }
}

struct RealtimeNotice: View {
    @EnvironmentObject private var realtime: RealtimeStore
    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            if !realtime.configuration.enabled {
                NavigationLink { RealtimeSettingsView() } label: {
                    Label("Attiva ritardi e orari stimati", systemImage: "antenna.radiowaves.left.and.right").font(.subheadline.weight(.semibold))
                }
            } else if let message = realtime.message {
                Label(message, systemImage: "exclamationmark.circle").font(.caption).foregroundStyle(.orange)
            } else if realtime.loading { ProgressView("Aggiorno gli arrivi…").font(.caption) }
            else if let stamp = realtime.snapshot?.timestamp {
                Label("BusOne · aggiornamento \(stamp.formatted(.dateTime.hour().minute().second()))", systemImage: "arrow.triangle.2.circlepath").font(.caption).foregroundStyle(.secondary)
            }
            DisclosureGroup("Come leggere gli orari") {
                Text("Teorico: orario ufficiale. Stimato: previsione della singola fermata. Verde: in orario; arancione: ritardo; blu: anticipo. “Arrivato alle” indica un arrivo confermato dal feed; sotto trovi lo scarto effettivo. Il trattino indica una stima assente o troppo vecchia.")
                Text("Il ritardo della corsa è lo scarto attuale indicato da BusOne. La previsione a una singola fermata può essere diversa. La posizione è simulata. Gli itinerari restano calcolati sugli orari programmati.")
            }.font(.caption).foregroundStyle(.secondary)
        }.padding(.vertical, 4)
    }
}

struct StopTimeStatusView: View {
    @EnvironmentObject private var realtime: RealtimeStore
    let run: TripOccurrence
    let time: StopTime
    var departure: Bool?
    let now: Date
    var body: some View {
        let departure = self.departure ?? run.isOrigin(time)
        let estimate = realtime.estimate(run, time, departure: departure, now: now)
        VStack(alignment: .leading, spacing: 8) {
            TimetableSummary(scheduled: run.scheduled(time, departure: departure), estimate: estimate, fallback: realtime.unavailableLabel)
            if let observed = estimate?.observedAt {
                Text("Rilevazione \(observed.formatted(.dateTime.hour().minute().second()))").font(.caption2).foregroundStyle(.secondary)
            }
        }
    }
}

struct TripTimetableView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var realtime: RealtimeStore
    @Environment(\.scenePhase) private var scenePhase
    let run: TripOccurrence
    var selectedSequence: Int? = nil
    @State private var now = Date()
    @State private var followBus = true
    private var times: [StopTime] { run.trip.times.filter { model.feed?.stops[$0.stopID] != nil } }
    private var reference: StopTime? {
        if let selectedSequence, let chosen = run.trip.times.first(where: { $0.sequence == selectedSequence }) { return chosen }
        return realtime.referenceStop(run, at: now)
    }
    var body: some View {
        let progress = realtime.progress(run, at: now, feed: model.feed)
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    summary(progress: progress)
                        .padding(16)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20))
                    HStack {
                        Text("Fermate").font(.headline)
                        Spacer()
                        Text("\(times.count) passaggi").font(.caption).foregroundStyle(.secondary)
                    }.padding(.horizontal, 4)
                    // No List row insets, separators or gaps between consecutive rail segments.
                    VStack(spacing: 0) {
                        ForEach(times, id: \.sequence) { time in
                            if let stop = model.feed?.stops[time.stopID] {
                                TimetableStopRow(run: run, time: time, stop: stop,
                                    selected: selectedSequence == time.sequence,
                                    first: times.first?.sequence == time.sequence,
                                    last: times.last?.sequence == time.sequence,
                                    progress: progress, now: now)
                                    .background(alignment: .top) {
                                        if progress?.sequence == time.sequence {
                                            Color.clear.frame(height: 1).id("bus-focus")
                                        }
                                    }
                                    .id(time.sequence)
                            }
                        }
                    }
                    .padding(.top, 12)
                    .backgroundPreferenceValue(StopNodeAnchors.self) { anchors in
                        StopRail(anchors: anchors, sequences: times.map(\.sequence))
                    }
                    .overlayPreferenceValue(StopNodeAnchors.self) { anchors in
                        BusRailMarker(anchors: anchors, sequences: times.map(\.sequence), progress: progress)
                    }
                    .background(Color(uiColor: .secondarySystemGroupedBackground))
                    .clipShape(RoundedRectangle(cornerRadius: 20))
                    Text("Il pallino pulsante segue il bus: sul tratto mentre viaggia, sul nodo quando è in sosta. La riga azzurra indica la fermata attuale o quella in arrivo. Posizione stimata; senza dati recenti l’indicatore si spegne.")
                        .font(.caption).foregroundStyle(.secondary).padding(.horizontal, 4)
                }
                .padding(.horizontal, 16).padding(.vertical, 12)
                .frame(maxWidth: 760).frame(maxWidth: .infinity)
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .simultaneousGesture(DragGesture(minimumDistance: 10).onChanged { _ in followBus = false })
            .task(id: focusKey(progress)) {
                guard followBus, progress != nil else { return }
                await Task.yield()
                withAnimation(.easeInOut(duration: 0.3)) { proxy.scrollTo("bus-focus", anchor: .center) }
            }
            .refreshable { await realtime.refresh(feed: model.feed, force: true); now = Date() }
            .toolbar {
                ToolbarItemGroup(placement: .primaryAction) {
                    if progress != nil {
                        Button {
                            followBus = true
                            withAnimation { proxy.scrollTo("bus-focus", anchor: .center) }
                        } label: { Image(systemName: followBus ? "bus.fill" : "bus") }
                        .accessibilityLabel("Segui la posizione stimata del bus")
                        .accessibilityValue(followBus ? "Attivo" : "Disattivo")
                    }
                    if let sequence = reference?.sequence {
                        Button {
                            followBus = false
                            withAnimation { proxy.scrollTo(sequence, anchor: .center) }
                        } label: { Image(systemName: "scope") }
                        .accessibilityLabel(selectedSequence == nil ? "Vai alla fermata di riferimento" : "Vai alla tua fermata di salita")
                    }
                }
            }
        }
        .navigationTitle("Corsa \(run.route.shortName)").navigationBarTitleDisplayMode(.inline)
        .task { realtime.track(run) }
        .task(id: scenePhase) {
            guard scenePhase == .active else { return }
            while !Task.isCancelled {
                let current = Date()
                if run.departure <= current.addingTimeInterval(86400) && run.arrival >= current.addingTimeInterval(-7200) {
                    await realtime.refresh(feed: model.feed)
                    await realtime.refreshPosition(for: run)
                }
                now = Date()
                do { try await Task.sleep(for: .seconds(10)) } catch { return }
            }
        }
    }
    private func focusKey(_ progress: TripProgress?) -> String {
        guard let progress else { return "unavailable" }
        return "\(progress.sequence)-\(progress.phase == .atStop ? "stop" : "moving")"
    }
    private func positionTitle(_ progress: TripProgress) -> String {
        guard let index = times.firstIndex(where: { $0.sequence == progress.sequence }) else { return "Posizione stimata" }
        func name(_ time: StopTime) -> String { model.feed?.stops[time.stopID]?.name ?? time.stopID }
        if progress.phase == .atStop { return "Sosta a \(name(times[index]))" }
        if index > 0 { return "Tra \(name(times[index-1])) e \(name(times[index]))" }
        return "In avvicinamento a \(name(times[index]))"
    }
    private func summary(progress: TripProgress?) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                RouteBadge(route: run.route)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Verso \(run.trip.headsign)").font(.title3.bold()).fixedSize(horizontal: false, vertical: true)
                    Text(run.departure, format: .dateTime.weekday().day().month()).font(.caption).foregroundStyle(.secondary)
                }
            }
            if let delay = realtime.tripDelay(run, at: now) {
                TripDelayLabel(seconds: delay)
            }
            if let time = reference {
                Divider()
                let name = model.feed?.stops[time.stopID]?.name ?? time.stopID
                Text(run.isOrigin(time) ? "Partenza da \(name)" : "Arrivo a \(name)").font(.subheadline)
                    .fixedSize(horizontal: false, vertical: true)
                TimetableSummary(scheduled: run.displayTime(time), estimate: realtime.estimate(run, time, now: now), fallback: realtime.unavailableLabel)
            }
            if let progress, times.contains(where: { $0.sequence == progress.sequence }) {
                HStack(alignment: .top, spacing: 7) {
                    Image(systemName: "bus.fill").frame(width: 16, height: 16)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(positionTitle(progress))
                            .font(.caption.weight(.semibold))
                        Text("Posizione stimata · \(progress.observedAt.formatted(.dateTime.hour().minute().second()))")
                            .font(.caption2)
                    }
                }.foregroundStyle(Color.railBlue)
            } else {
                Text("Posizione del bus non disponibile").font(.caption).foregroundStyle(.secondary)
            }
            RealtimeNotice()
        }
    }
}
