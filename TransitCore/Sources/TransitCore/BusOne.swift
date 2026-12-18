import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// The app identifies the project. Per-user contact data is never needed.
public enum BusOneEndpoint: String, CaseIterable, Sendable {
    case catalog = "gtfs.zip"
    case updates = "gtfs-rt/trip-updates.json"
    case positions = "gtfs-rt/vehicle-positions.json"

    public func request(version: String) -> URLRequest {
        let url = URL(string: "https://proxy.busone.app/trentino/" + rawValue)!
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData)
        switch self {
        case .catalog: request.timeoutInterval = 60
        case .updates: request.timeoutInterval = 20
        case .positions: request.timeoutInterval = 15
        }
        let client = "GhostYT23 TrentoMove/\(version); https://github.com/GhostYT23/TrentoMove/issues"
        request.setValue(client, forHTTPHeaderField: "X-BusOne-Client")
        request.setValue("nonprofit", forHTTPHeaderField: "X-BusOne-Use")
        if self != .catalog { request.setValue("application/json", forHTTPHeaderField: "Accept") }
        return request
    }
}

public struct RealtimePreferences: Codable, Equatable, Sendable {
    public let enabled: Bool

    public init(enabled: Bool = true) { self.enabled = enabled }

    public static func load(from file: URL) throws -> Self {
        let data: Data
        do {
            data = try Data(contentsOf: file)
        } catch CocoaError.fileReadNoSuchFile {
            return Self()
        }
        let saved = try JSONDecoder().decode(Self.self, from: data)
        // Codable ignores the old contact field. Remove it from disk as well.
        if data != (try JSONEncoder().encode(saved)) { try saved.save(to: file) }
        return saved
    }

    public func save(to file: URL) throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(self).write(to: file, options: .atomic)
    }
}
