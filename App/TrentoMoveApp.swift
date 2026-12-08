import SwiftUI
import SwiftData
import TransitCore

@Model final class SavedPlace {
    @Attribute(.unique) var placeID: String
    var name: String
    var latitude: Double
    var longitude: Double
    var stopID: String?
    var favorite: Bool
    var usedAt: Date
    init(_ place: Place, favorite: Bool) {
        placeID = place.id; name = place.name; latitude = place.coordinate.latitude; longitude = place.coordinate.longitude
        stopID = place.stopID; self.favorite = favorite; usedAt = Date()
    }
    var place: Place { Place(id: placeID, name: name, coordinate: Coordinate(latitude, longitude), stopID: stopID) }
}

@MainActor final class AppModel: ObservableObject {
    @Published var feed: Feed? {
        didSet { realtime.invalidateFeed(); directions = feed.map { StopDirectionIndex(feed: $0) } ?? StopDirectionIndex() }
    }
    @Published var directions = StopDirectionIndex()
    @Published var locating = false
    @Published var usingLocation = false
    @Published var candidateStopCount = 0
    @Published var walkingWarning: String?
    @Published var loading = false
    @Published var searching = false
    @Published var status = "Preparo gli orari…"
    @Published var error: String?
    @Published var from: Place? { didSet { if oldValue != from { invalidateInputs(); usingLocation = false } } }
    @Published var to: Place? { didSet { if oldValue != to { invalidateInputs() } } }
    @Published var mode: SearchMode = .now { didSet { if oldValue != mode { invalidateInputs() } } }
    @Published var date: Date = Date() { didSet { if oldValue != date { invalidateInputs() } } }
    @Published var results: [Journey] = []
    @Published var maxWalking: Int = 900 { didSet { if oldValue != maxWalking { invalidateInputs() } } }
    @Published var maxChanges: Int = 2 { didSet { if oldValue != maxChanges { invalidateInputs() } } }
    @Published var transferBuffer: Int = 120 { didSet { if oldValue != transferBuffer { invalidateInputs() } } }
    private let repository = FeedRepository()
    private let planner = JourneyPlanner()
    let location = LocationService()
    let realtime = RealtimeStore()
    private var searchTask: Task<Void, Never>?
    private var searchGeneration = UUID()
    func start() async {
        guard feed == nil, !loading else { return }
        loading = true; defer { loading = false }
        do { feed = try await repository.load(); error = nil }
        catch { self.error = error.localizedDescription }
    }
    func refresh() async {
        guard !loading else { return }
        cancelSearch(); loading = true; status = "Scarico e verifico gli orari…"; defer { loading = false }
        do { feed = try await repository.refresh(); error = nil; results = [] }
        catch { self.error = error.localizedDescription }
    }
    func cancelSearch() { searchTask?.cancel(); searchGeneration = UUID(); searching = false }
    private func invalidateInputs() {
        cancelSearch(); results = []; candidateStopCount = 0; walkingWarning = nil
    }
    func directionSummary(for place: Place?) -> String? {
        guard let id = place?.stopID else { return nil }
        return directions.summary(at: id)
    }
    func search() {
        cancelSearch(); results = []; error = nil; walkingWarning = nil; candidateStopCount = 0
        guard let feed, let from, let to else { error = "Scegli partenza e destinazione."; return }
        let generation = UUID(); searchGeneration = generation
        var selectedDate = mode == .now ? Date() : date
        if mode == .last {
            let next = feed.clock.calendar.date(byAdding: .day, value: 1, to: feed.clock.calendar.startOfDay(for: date))!
            selectedDate = next.addingTimeInterval(-1)
        }
        let request = RoutingRequest(date: selectedDate, mode: mode, maxChanges: maxChanges, maxWalkSeconds: maxWalking, transferBuffer: transferBuffer)
        searching = true; status = "Cerco le fermate utili…"
        let reportProgress: @MainActor @Sendable (String) -> Void = { [weak self] message in
            guard let self, self.searchGeneration == generation else { return }
            self.status = message
        }
        searchTask = Task {
            do {
                let outcome = try await planner.plan(feed: feed, from: from, to: to, request: request, status: reportProgress)
                guard generation == searchGeneration, !Task.isCancelled else { return }
                results = outcome.journeys
                candidateStopCount = outcome.candidateStopCount
                if outcome.unavailableWalkingPaths > 0 {
                    walkingWarning = "Alcuni collegamenti a piedi non erano verificabili e sono stati esclusi. Il consiglio considera i percorsi verificati."
                }
            } catch is CancellationError { }
            catch { if generation == searchGeneration { self.error = error.localizedDescription } }
            if generation == searchGeneration { searching = false }
        }
    }
    func locateAndSearch() async {
        guard !locating else { return }
        cancelSearch(); results = []; error = nil; locating = true; status = "Cerco la tua posizione…"
        defer { locating = false }
        do {
            let current = try await location.locate()
            from = current; usingLocation = true
            if to != nil { search() }
            else { error = "Posizione impostata. Scegli dove vuoi arrivare, poi tocca Trova il percorso." }
        } catch { self.error = error.localizedDescription }
    }
}

@main struct TrentoMoveApp: App {
    @StateObject private var model = AppModel()
    var body: some Scene {
        WindowGroup {
            LaunchExperience().environmentObject(model).environmentObject(model.realtime)
                .tint(Color.brand)
                .environment(\.locale, Locale(identifier: "it_IT"))
                .environment(\.timeZone, TimeZone(identifier: "Europe/Rome")!)
                .task { await model.start() }
        }
        .modelContainer(for: SavedPlace.self)
    }
}
extension Color {
    static let brandFill = Color(red: 0.05, green: 0.42, blue: 0.34)
    static let brand = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark ? UIColor(red: 0.45, green: 0.88, blue: 0.75, alpha: 1) : UIColor(red: 0.05, green: 0.42, blue: 0.34, alpha: 1)
    })
    init(hex: String) {
        let n = UInt64(hex, radix: 16) ?? 0x167C69
        self.init(red: Double((n >> 16) & 255)/255, green: Double((n >> 8) & 255)/255, blue: Double(n & 255)/255)
    }
}
