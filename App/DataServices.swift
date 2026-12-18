import Foundation
import MapKit
import CoreLocation
import ZIPFoundation
import TransitCore

extension Coordinate {
    var cl: CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: latitude, longitude: longitude) }
    init(_ coordinate: CLLocationCoordinate2D) { self.init(coordinate.latitude, coordinate.longitude) }
}
extension String {
    var searchKey: String {
        let folded = folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "it_IT"))
        let clean = String(String.UnicodeScalarView(folded.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }))
        return clean.replacingOccurrences(of: "sdona", with: "sandona")
            .replacingOccurrences(of: "pdante", with: "piazzadante")
            .replacingOccurrences(of: "pfiera", with: "piazzafiera")
    }
}
actor FeedRepository {
    static let source = URL(string: "https://www.trentinotrasporti.it/opendata/google_transit_urbano_tte.zip")!
    private let database: URL
    private var current: Feed?
    init() {
        database = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("TrentoMove", isDirectory: true).appendingPathComponent("transit.sqlite")
    }
    func load() throws -> Feed {
        if let current { return current }
        if let cached = try? FeedStore.load(from: database) { current = cached; return cached }
        guard let seed = Bundle.main.url(forResource: "urban-seed", withExtension: "zip") else { throw TransitError.invalid("Archivio iniziale mancante.") }
        return try install(seed)
    }
    func refresh() async throws -> Feed {
        var request = URLRequest(url: Self.source, cachePolicy: .reloadRevalidatingCacheData, timeoutInterval: 45)
        request.setValue("TrentoMove/\(AppInfo.version) (iOS)", forHTTPHeaderField: "User-Agent")
        let (file, response) = try await URLSession.shared.download(for: request)
        defer { try? FileManager.default.removeItem(at: file) }
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else { throw TransitError.invalid("Download orari non disponibile. Restano validi i dati già salvati.") }
        let size = (try FileManager.default.attributesOfItem(atPath: file.path)[.size] as? NSNumber)?.intValue ?? 0
        guard size > 0, size < 25_000_000 else { throw TransitError.invalid("Archivio GTFS di dimensione non valida.") }
        return try install(file, requireCurrent: true)
    }
    private func install(_ zip: URL, requireCurrent: Bool = false) throws -> Feed {
        let fm = FileManager.default, folder = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: folder) }
        let archive = try Archive(url: zip, accessMode: .read)
        let names: Set<String> = ["agency.txt","routes.txt","stops.txt","trips.txt","stop_times.txt","calendar.txt","calendar_dates.txt","feed_info.txt","transfers.txt","shapes.txt","frequencies.txt"]
        var total: UInt64 = 0, extracted = Set<String>()
        for entry in archive where names.contains(entry.path) {
            guard entry.type == .file, extracted.insert(entry.path).inserted else { throw TransitError.invalid("Archivio GTFS non valido.") }
            total += entry.uncompressedSize
            guard total < 150_000_000 else { throw TransitError.invalid("Archivio GTFS troppo grande.") }
            let checksum = try archive.extract(entry, to: folder.appendingPathComponent(entry.path))
            guard checksum == entry.checksum else { throw TransitError.invalid("Archivio GTFS corrotto.") }
        }
        let feed = try GTFSImporter.load(directory: folder)
        if requireCurrent && !feed.covers(Date()) {
            throw TransitError.invalid("Gli orari scaricati non coprono oggi. Ho mantenuto quelli salvati.")
        }
        try FeedStore.save(feed, to: database)
        current = feed
        return feed
    }
}

@MainActor
final class PlaceSearch: NSObject, ObservableObject, MKLocalSearchCompleterDelegate {
    @Published var suggestions: [MKLocalSearchCompletion] = []
    @Published var message: String?
    private let completer = MKLocalSearchCompleter()
    override init() {
        super.init(); completer.delegate = self; completer.resultTypes = [.address, .pointOfInterest]
        completer.region = MKCoordinateRegion(center: CLLocationCoordinate2D(latitude: 46.07, longitude: 11.12), latitudinalMeters: 22000, longitudinalMeters: 18000)
    }
    func update(_ query: String) {
        message = nil
        if query.trimmingCharacters(in: .whitespaces).isEmpty { completer.cancel(); suggestions = [] }
        else { completer.queryFragment = query }
    }
    nonisolated func completerDidUpdateResults(_ completer: MKLocalSearchCompleter) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.suggestions = self.completer.results
        }
    }
    nonisolated func completer(_ completer: MKLocalSearchCompleter, didFailWithError error: Error) {
        Task { @MainActor [weak self] in
            self?.suggestions = []
            self?.message = "Ricerca indirizzi non disponibile. Puoi cercare le fermate salvate."
        }
    }
    func resolve(_ completion: MKLocalSearchCompletion) async throws -> Place {
        let response = try await MKLocalSearch(request: MKLocalSearch.Request(completion: completion)).start()
        guard let item = response.mapItems.first else { throw TransitError.invalid("Luogo non trovato.") }
        return Place(name: item.name ?? completion.title, coordinate: Coordinate(item.placemark.coordinate))
    }
}

@MainActor
final class LocationService: NSObject, ObservableObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    private var pending: CheckedContinuation<Place, Error>?
    override init() { super.init(); manager.delegate = self; manager.desiredAccuracy = kCLLocationAccuracyNearestTenMeters }
    func locate() async throws -> Place {
        if pending != nil { throw TransitError.invalid("Localizzazione già in corso.") }
        return try await withCheckedThrowingContinuation { continuation in
            pending = continuation
            switch manager.authorizationStatus {
            case .notDetermined: manager.requestWhenInUseAuthorization()
            case .authorizedAlways, .authorizedWhenInUse: manager.requestLocation()
            default: finish(.failure(TransitError.invalid("Posizione non autorizzata. Puoi inserire la partenza a mano.")))
            }
        }
    }
    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor [weak self] in self?.handleAuthorization() }
    }
    private func handleAuthorization() {
        guard pending != nil else { return }
        switch manager.authorizationStatus {
        case .authorizedAlways, .authorizedWhenInUse: manager.requestLocation()
        case .denied, .restricted: finish(.failure(TransitError.invalid("Posizione non autorizzata.")))
        default: break
        }
    }
    private struct Fix: Sendable {
        let coordinate: Coordinate
        let accuracy: Double
        let timestamp: Date
    }
    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let location = locations.last else { return }
        let fix = Fix(coordinate: Coordinate(location.coordinate), accuracy: location.horizontalAccuracy, timestamp: location.timestamp)
        Task { @MainActor [weak self] in self?.handleFix(fix) }
    }
    private func handleFix(_ fix: Fix) {
        guard fix.accuracy >= 0, fix.accuracy <= 200,
              abs(fix.timestamp.timeIntervalSinceNow) <= 60 else {
            finish(.failure(TransitError.invalid("Posizione troppo imprecisa o non aggiornata. Riprova all'aperto oppure scegli la partenza sulla mappa."))); return
        }
        finish(.success(Place(name: "La mia posizione", coordinate: fix.coordinate)))
    }
    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        let message = error.localizedDescription
        Task { @MainActor [weak self] in self?.finish(.failure(TransitError.invalid(message))) }
    }
    private func finish(_ result: Result<Place, Error>) { let continuation = pending; pending = nil; continuation?.resume(with: result) }
}

/// MapKit requests are sequential and cached by exact coordinates, not geodesic estimates.
@MainActor
final class WalkingService {
    private var cache: [String: WalkPath] = [:]
    private let file: URL
    init() {
        file = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("TrentoMove-walks.json")
        if let data = try? Data(contentsOf: file), let saved = try? JSONDecoder().decode([String: WalkPath].self, from: data) { cache = saved }
    }
    var knownPaths: [WalkPath] { Array(cache.values) }
    private func key(_ from: Place, _ to: Place) -> String { WalkPath.coordinateKey(from: from, to: to) }
    func cached(from: Place, to: Place) -> WalkPath? {
        guard var path = cache[key(from,to)] else { return nil }
        path.from = from; path.to = to; return path
    }
    func route(from: Place, to: Place) async throws -> WalkPath {
        if from.stopID != nil && from.stopID == to.stopID {
            return WalkPath(from: from, to: to, seconds: 0, meters: 0, points: [from.coordinate])
        }
        if let path = cached(from: from, to: to) { return path }
        try Task.checkCancellation()
        let request = MKDirections.Request()
        request.source = MKMapItem(placemark: MKPlacemark(coordinate: from.coordinate.cl))
        request.destination = MKMapItem(placemark: MKPlacemark(coordinate: to.coordinate.cl))
        request.transportType = .walking; request.requestsAlternateRoutes = false
        let directions = MKDirections(request: request)
        let response = try await withTaskCancellationHandler(operation: { try await directions.calculate() }, onCancel: { directions.cancel() })
        guard let route = response.routes.first else { throw TransitError.walkingUnavailable }
        let points = route.polyline.points()
        let coordinates = (0..<route.polyline.pointCount).map { Coordinate(points[$0].coordinate) }
        let path = WalkPath(from: from, to: to, seconds: Int(ceil(route.expectedTravelTime)), meters: route.distance, points: coordinates)
        cache[key(from,to)] = path
        if let data = try? JSONEncoder().encode(cache) { try? data.write(to: file, options: .atomic) }
        return path
    }
}

@MainActor
final class JourneyPlanner {
    let walking = WalkingService()
    func plan(feed: Feed, from: Place, to: Place, request: RoutingRequest,
              status: @MainActor @escaping @Sendable (String) -> Void) async throws -> PlanningResult {
        try await VerifiedJourneyPlanner().plan(feed: feed, from: from, to: to, request: request,
            knownPaths: walking.knownPaths,
            walking: { [walking] a, b in try await walking.route(from: a, to: b) },
            status: { message in await status(message) })
    }
}
