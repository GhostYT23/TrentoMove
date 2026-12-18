import XCTest
import TransitCore

final class BusOneTests: XCTestCase {
    private let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    private var file: URL { folder.appendingPathComponent("realtime.json") }

    override func tearDown() {
        try? FileManager.default.removeItem(at: folder)
        super.tearDown()
    }

    func testFreshInstallNeedsNoSetupAndRespectsChanges() throws {
        XCTAssertTrue(try RealtimePreferences.load(from: file).enabled)
        try RealtimePreferences(enabled: false).save(to: file)
        XCTAssertFalse(try RealtimePreferences.load(from: file).enabled)
        try RealtimePreferences(enabled: true).save(to: file)
        XCTAssertTrue(try RealtimePreferences.load(from: file).enabled)
    }

    func testUpgradeRemovesLegacyAddressAndKeepsEitherChoice() throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for enabled in [false, true] {
            let legacy = #"{"contact":"rider@example.com","enabled":\#(enabled)}"#
            try Data(legacy.utf8).write(to: file)
            XCTAssertEqual(try RealtimePreferences.load(from: file).enabled, enabled)
            let saved = try JSONSerialization.jsonObject(with: Data(contentsOf: file))
            XCTAssertEqual(saved as? [String: Bool], ["enabled": enabled])
        }
    }

    func testCorruptSettingsAreNotTreatedAsFirstLaunch() throws {
        try RealtimePreferences(enabled: false).save(to: file)
        try Data("{}".utf8).write(to: file)
        XCTAssertThrowsError(try RealtimePreferences.load(from: file))
    }

    func testRequestsIdentifyOnlyProjectAndVersion() {
        for endpoint in BusOneEndpoint.allCases {
            let request = endpoint.request(version: "1.2.3")
            XCTAssertEqual(request.url?.absoluteString, "https://proxy.busone.app/trentino/" + endpoint.rawValue)
            XCTAssertNil(request.httpBody)
            XCTAssertEqual(request.value(forHTTPHeaderField: "X-BusOne-Client"),
                           "GhostYT23 TrentoMove/1.2.3; https://github.com/GhostYT23/TrentoMove/issues")
            XCTAssertEqual(request.value(forHTTPHeaderField: "X-BusOne-Use"), "nonprofit")
            XCTAssertEqual(request.value(forHTTPHeaderField: "Accept"), endpoint == .catalog ? nil : "application/json")
        }
    }
}
