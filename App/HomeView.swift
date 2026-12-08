import SwiftUI
import MapKit
import SwiftData
import TransitCore

enum SearchTarget: String, Identifiable { case from, to; var id: String { rawValue } }
struct RootView: View {
    var body: some View {
        TabView {
            HomeView().tabItem { Label("Esplora", systemImage: "map") }
            LinesView().tabItem { Label("Linee", systemImage: "bus") }
            SavedView().tabItem { Label("Salvati", systemImage: "bookmark") }
        }
    }
}
struct HomeView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.modelContext) private var context
    @Query(sort: \SavedPlace.usedAt, order: .reverse) private var places: [SavedPlace]
    @State private var searchTarget: SearchTarget?
    @State private var mapTarget: SearchTarget?
    @State private var selectedJourney: Journey?
    @State private var selectedStop: Stop?
    @State private var settings = false
    @State private var schedulePicker = false
    @State private var position: MapCameraPosition = .region(MKCoordinateRegion(center: CLLocationCoordinate2D(latitude: 46.071, longitude: 11.121), latitudinalMeters: 4800, longitudinalMeters: 4800))
    @State private var visibleCenter = Coordinate(46.071, 11.121)
    var body: some View {
        NavigationStack {
            GeometryReader { geometry in
                let wide = geometry.size.width > geometry.size.height
                let panelWidth = min(420.0, max(300.0, geometry.size.width * 0.48))
                ZStack(alignment: .topLeading) {
                    // Keep a single native map mounted across rotation.
                    mapSurface
                        .padding(.leading, wide ? panelWidth : 0)
                        .ignoresSafeArea(edges: .top)
                    if wide {
                        ScrollView {
                            VStack(spacing: 16) {
                                searchPanel
                                bottomPanel(expanded: true)
                            }.padding(.bottom, 12)
                        }
                        .frame(width: panelWidth)
                        .frame(maxHeight: .infinity)
                        .background(.regularMaterial)
                    } else if typeSize.isAccessibilitySize {
                        ScrollView { searchPanel }.frame(maxHeight: geometry.size.height * 0.5)
                    } else {
                        searchPanel
                    }
                }
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    if !wide { bottomPanel(expanded: false, resultHeight: min(280, geometry.size.height * 0.30)) }
                }
            }
            .toolbar(.hidden, for: .navigationBar)
            .sheet(item: $searchTarget) { target in PlaceSearchView(target: target) { select($0, for: target) } }
            .sheet(item: $selectedJourney) { JourneyDetailView(journey: $0) }
            .sheet(item: $selectedStop) { StopDetailView(stop: $0) }
            .sheet(isPresented: $settings) { SettingsView() }
            .sheet(isPresented: $schedulePicker) { TravelScheduleView() }
        }
    }
    private var mapSurface: some View {
        StableMapSurface {
        MapReader { proxy in
            Map(position: $position) {
                UserAnnotation()
                ForEach(nearby) { stop in
                    Annotation(stop.name + " · " + model.directions.summary(at: stop.id), coordinate: stop.coordinate.cl) {
                        Button { selectedStop = stop } label: {
                            Image(systemName: "bus.fill").font(.caption).padding(8).foregroundStyle(.white)
                                .background(Color.brandFill, in: Circle()).overlay(Circle().stroke(.white, lineWidth: 2))
                        }.accessibilityLabel("Fermata \(stop.name), \(model.directions.summary(at: stop.id)), codice \(stop.code)")
                    }
                }
                if let from = model.from { Marker("Partenza", systemImage: "circle.fill", coordinate: from.coordinate.cl).tint(Color.brand) }
                if let to = model.to { Marker("Arrivo", systemImage: "flag.fill", coordinate: to.coordinate.cl).tint(.orange) }
            }
            .mapStyle(.standard(elevation: .flat, pointsOfInterest: .excludingAll))
            .mapControls { MapCompass(); MapScaleView() }
            .onMapCameraChange(frequency: .onEnd) { visibleCenter = Coordinate($0.region.center) }
            .onTapGesture { point in
                guard let target = mapTarget, let coordinate = proxy.convert(point, from: .local) else { return }
                select(Place(name: "Punto sulla mappa", coordinate: Coordinate(coordinate)), for: target); mapTarget = nil
            }
        }
        }
    }
    private var searchPanel: some View {
        VStack(spacing: 10) {
            HStack {
                HStack(spacing: 7) { Image(systemName: "arrow.triangle.branch"); Text("trento").fontWeight(.bold) + Text(" move") }
                    .font(.title3).padding(.horizontal, 14).padding(.vertical, 10).background(.regularMaterial, in: Capsule())
                Spacer()
                Button { settings = true } label: { Image(systemName: "slider.horizontal.3").padding(13).background(.regularMaterial, in: Circle()) }.accessibilityLabel("Impostazioni")
            }
            VStack(spacing: 0) {
                HStack(spacing: 12) {
                    VStack(spacing: 12) { Circle().stroke(Color.brand, lineWidth: 3).frame(width: 10, height: 10); Rectangle().fill(Color.secondary.opacity(0.25)).frame(width: 1, height: 18); Image(systemName: "mappin.circle.fill").foregroundStyle(.orange) }
                    VStack(alignment: .leading, spacing: 0) {
                        Button { searchTarget = .from } label: { CompactEndpointLabel(place: model.from, placeholder: "Da dove parti?").foregroundStyle(model.from == nil ? .secondary : .primary).frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 11) }
                        Divider()
                        Button { searchTarget = .to } label: { CompactEndpointLabel(place: model.to, placeholder: "Dove vuoi andare?").foregroundStyle(model.to == nil ? .secondary : .primary).frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 11) }
                    }
                    Button {
                        let old = model.from; model.from = model.to; model.to = old; model.results = []
                    } label: { Image(systemName: "arrow.up.arrow.down").padding(12) }.accessibilityLabel("Inverti partenza e arrivo")
                }.padding(.horizontal, 16)
                Divider()
                HStack {
                    Button { schedulePicker = true } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            Label(model.mode.rawValue, systemImage: "clock")
                            if model.mode == .now { Text("Cambia data e ora").font(.caption) }
                            else { Text(model.date, format: .dateTime.day().month().hour().minute()).font(.caption) }
                        }.font(.subheadline.weight(.medium))
                    }
                    Spacer()
                    Menu {
                        Button("Scegli partenza sulla mappa") { mapTarget = .from }
                        Button("Scegli arrivo sulla mappa") { mapTarget = .to }
                    } label: { Image(systemName: "mappin.and.ellipse").frame(width: 44, height: 44) }.accessibilityLabel("Scegli un punto sulla mappa")
                }.padding(.horizontal, 16)
                Button {
                    Task { await model.locateAndSearch() }
                } label: {
                    Label(model.to == nil ? "Usa la mia posizione" : "Fermata migliore da qui", systemImage: "location.fill")
                        .font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 16).padding(.vertical, 11)
                }.disabled(model.feed == nil || model.loading || model.searching || model.locating)

            }.background(.regularMaterial, in: RoundedRectangle(cornerRadius: 22)).overlay(RoundedRectangle(cornerRadius: 22).stroke(Color.primary.opacity(0.06), lineWidth: 1)).shadow(color: .black.opacity(0.08), radius: 16, y: 6)
            if let target = mapTarget {
                HStack { Text("Tocca la mappa: \(target == .from ? "partenza" : "arrivo")"); Spacer(); Button("Annulla") { mapTarget = nil } }
                    .font(.subheadline).padding().background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
            }
        }.padding(.horizontal, 16).padding(.top, 8)
    }
    private var nearby: [Stop] {
        Array((model.feed?.stops.values.filter { $0.coordinate.distance(to: visibleCenter) < 1400 } ?? [])
            .sorted { $0.coordinate.distance(to: visibleCenter) < $1.coordinate.distance(to: visibleCenter) }.prefix(35))
    }
    private func bottomPanel(expanded: Bool, resultHeight: CGFloat = 280) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Color.clear.frame(height: 3)
            if model.loading || model.searching || model.locating {
                HStack { ProgressView(); Text(model.status).font(.subheadline); Spacer(); if model.searching { Button("Annulla") { model.cancelSearch() } } }
            } else if !model.results.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Scegli il percorso").font(.headline)
                    Label("Orari programmati", systemImage: "calendar").font(.caption).foregroundStyle(.secondary)
                }
                if expanded {
                    resultCards
                } else {
                    ScrollView { resultCards }.frame(maxHeight: resultHeight)
                }
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Dove andiamo?").font(.title3.bold())
                    Text("Urbano di Trento").font(.caption2).foregroundStyle(.secondary)
                }
                if !places.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack { ForEach(places.filter(\.favorite).prefix(6)) { saved in
                            Button { model.to = saved.place } label: { Label(saved.name, systemImage: "star.fill").font(.subheadline).padding(10).background(Color.brand.opacity(0.08), in: Capsule()) }
                        } }
                    }
                }
            }
            if let error = model.error {
                HStack(alignment: .top) {
                    Image(systemName: "exclamationmark.circle")
                    Text(error).font(.footnote)
                    Spacer(minLength: 0)
                    Button { model.error = nil } label: { Image(systemName: "xmark") }.accessibilityLabel("Chiudi errore")
                }.foregroundStyle(.orange)
            }
            Button {
                remember(model.from); remember(model.to); model.search()
            } label: { HStack { Image(systemName: "arrow.turn.up.right"); Text("Trova il percorso").fontWeight(.semibold); Spacer(); Image(systemName: "arrow.right") }.padding(16).frame(maxWidth: .infinity) }
                .buttonStyle(.plain).foregroundStyle(.white).background(Color.brandFill, in: RoundedRectangle(cornerRadius: 16))
                .disabled(model.feed == nil || model.from == nil || model.to == nil || model.loading || model.searching || model.locating)
                .opacity(model.feed == nil || model.from == nil || model.to == nil || model.searching ? 0.45 : 1)
            if model.feed == nil && !model.loading { Button("Riprova a caricare gli orari") { Task { await model.refresh() } } }
        }.padding(.horizontal, 20).padding(.bottom, 12).background(.regularMaterial, in: UnevenRoundedRectangle(topLeadingRadius: 24, topTrailingRadius: 24))
    }
    private var resultCards: some View {
        VStack(spacing: 10) {
            if model.usingLocation, let first = model.results.first {
                CompactBoardingAdvice(journey: first)
            }
            if let warning = model.walkingWarning { Text(warning).font(.caption).foregroundStyle(.orange) }
            ForEach(Array(model.results.enumerated()), id: \.element.id) { index, journey in
                Button { selectedJourney = journey } label: { JourneyCard(journey: journey, title: index == 0 ? (model.mode == .arrive || model.mode == .last ? "Partenza più tardi" : "Arrivo prima") : "Alternativa") }.buttonStyle(.plain)
            }
        }
    }
    private func select(_ place: Place, for target: SearchTarget) {
        if target == .from { model.from = place } else { model.to = place }
        position = .region(MKCoordinateRegion(center: place.coordinate.cl, latitudinalMeters: 2400, longitudinalMeters: 2400))
    }
    private func remember(_ place: Place?) {
        guard let place else { return }
        if let existing = places.first(where: { $0.placeID == place.id }) { existing.usedAt = Date() }
        else { context.insert(SavedPlace(place, favorite: false)) }
        do { try context.save() } catch { model.error = "Impossibile salvare la cronologia." }
    }
}

struct PlaceSearchView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @StateObject private var search = PlaceSearch()
    @State private var query = ""
    @State private var resolving = false
    @State private var error: String?
    let target: SearchTarget
    let select: (Place) -> Void
    var body: some View {
        NavigationStack {
            List {
                if resolving { ProgressView("Individuo il luogo…") }
                if let error { Text(error).foregroundStyle(.orange) }
                if let message = search.message { Text(message).font(.footnote).foregroundStyle(.secondary) }
                if target == .from {
                    Button {
                        dismiss()
                        Task { await model.locateAndSearch() }
                    } label: { Label("La mia posizione · scegli la fermata migliore", systemImage: "location.fill") }
                }
                Section("Fermate · punti di salita distinti per verso") {
                    ForEach(matches) { stop in
                        Button { select(stop.place); dismiss() } label: {
                            Label { StopIdentityLabel(stop: stop) } icon: { Image(systemName: "bus") }
                        }
                    }
                }
                Section("Indirizzi e luoghi") {
                    ForEach(search.suggestions, id: \.self) { suggestion in
                        Button {
                            resolving = true
                            Task {
                                defer { resolving = false }
                                do { select(try await search.resolve(suggestion)); dismiss() }
                                catch { self.error = error.localizedDescription }
                            }
                        } label: { VStack(alignment: .leading, spacing: 4) { Text(suggestion.title).foregroundStyle(.primary); Text(suggestion.subtitle).font(.caption).foregroundStyle(.secondary) } }.disabled(resolving)
                    }
                }
            }
            .searchable(text: $query, prompt: "Indirizzo, luogo o fermata")
            .task(id: query) {
                do { try await Task.sleep(for: .milliseconds(300)); try Task.checkCancellation(); search.update(query) } catch { }
            }
            .navigationTitle(target == .from ? "Partenza" : "Destinazione")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Chiudi") { dismiss() } } }
        }
    }
    private var matches: [Stop] {
        guard let feed = model.feed else { return [] }
        let key = query.searchKey
        return Array(feed.stops.values.filter { key.isEmpty || $0.name.searchKey.contains(key) || $0.code.searchKey.contains(key) || model.directions.directions(at: $0.id).contains { $0.headsign.searchKey.contains(key) } }
            .sorted { $0.name == $1.name ? $0.code < $1.code : $0.name < $1.name }.prefix(35))
    }
}
