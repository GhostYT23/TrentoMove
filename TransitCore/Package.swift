// swift-tools-version: 5.9
import PackageDescription
// Apple SDKs already supply SQLite; pkg-config is only useful on Linux.
#if os(Linux)
let sqliteTarget: Target = .systemLibrary(name: "CSQLite", pkgConfig: "sqlite3", providers: [.apt(["libsqlite3-dev"])])
#else
let sqliteTarget: Target = .systemLibrary(name: "CSQLite")
#endif
let package = Package(
    name: "TransitCore", platforms: [.iOS(.v17), .macOS(.v13)],
    products: [.library(name: "TransitCore", targets: ["TransitCore"])],
    targets: [
        sqliteTarget,
        .target(name: "TransitCore", dependencies: ["CSQLite"]),
        .testTarget(name: "TransitCoreTests", dependencies: ["TransitCore"])
    ])
