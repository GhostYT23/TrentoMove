import Foundation
import ZIPFoundation
import TransitCore

actor RealtimeCatalog {
    private var index: RealtimeIdentityIndex?
    private var localVersion: String?
    private var localImport: Date?
    private var builtAt: Date?
    func load(local: Feed, contact: String) async throws -> RealtimeIdentityIndex {
        if let index, localVersion == local.version, localImport == local.importedAt,
           let builtAt, Date().timeIntervalSince(builtAt) < 21600 { return index }
        let fm = FileManager.default
        let cache = fm.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("TrentoMove-BusOne.zip")
        let modified = (try? fm.attributesOfItem(atPath: cache.path)[.modificationDate]) as? Date
        if modified.map({ Date().timeIntervalSince($0) < 21600 }) != true {
            var request = URLRequest(url: URL(string: "https://proxy.busone.app/trentino/gtfs.zip")!, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 60)
            request.setValue("TrentoMove/0.4 personal; \(contact)", forHTTPHeaderField: "X-BusOne-Client")
            request.setValue("personal", forHTTPHeaderField: "X-BusOne-Use")
            let (download, response) = try await URLSession.shared.download(for: request)
            defer { try? fm.removeItem(at: download) }
            guard let http = response as? HTTPURLResponse, http.statusCode == 200 else { throw TransitError.invalid("Catalogo BusOne non disponibile\((response as? HTTPURLResponse).map { " (HTTP \($0.statusCode))" } ?? "").") }
            let size = (try fm.attributesOfItem(atPath: download.path)[.size] as? NSNumber)?.intValue ?? 0
            guard size > 0 && size < 40_000_000 else { throw TransitError.invalid("Catalogo BusOne di dimensione non valida.") }
            try Data(contentsOf: download).write(to: cache, options: .atomic)
        }
        let folder = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: folder) }
        let archive = try Archive(url: cache, accessMode: .read)
        let names: Set<String> = ["agency.txt","routes.txt","stops.txt","trips.txt","stop_times.txt","calendar.txt","calendar_dates.txt"]
        var extracted = Set<String>(), total: UInt64 = 0
        for entry in archive where names.contains(entry.path) {
            try Task.checkCancellation()
            guard entry.type == .file, extracted.insert(entry.path).inserted else { throw TransitError.invalid("Catalogo BusOne non valido.") }
            total += entry.uncompressedSize
            guard total < 220_000_000 else { throw TransitError.invalid("Catalogo BusOne troppo grande.") }
            let checksum = try archive.extract(entry, to: folder.appendingPathComponent(entry.path))
            guard checksum == entry.checksum else { throw TransitError.invalid("Catalogo BusOne corrotto.") }
        }
        let value = try RealtimeIdentityIndex(directory: folder, local: local)
        index = value; localVersion = local.version; localImport = local.importedAt; builtAt = Date()
        return value
    }
}
