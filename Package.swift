// swift-tools-version: 6.0
import PackageDescription

let package = Package(
  name: "OneLedger", platforms: [.macOS(.v14)],
  products: [
    .library(name: "LedgerCore", targets: ["LedgerCore"]),
    .executable(name: "OneLedger", targets: ["OneLedger"]),
    .executable(name: "LedgerAudit", targets: ["LedgerAudit"]),
  ],
  targets: [
    .target(name: "LedgerCore", linkerSettings: [.linkedLibrary("sqlite3")]),
    .executableTarget(name: "OneLedger", dependencies: ["LedgerCore"]),
    .executableTarget(name: "LedgerAudit", dependencies: ["LedgerCore"]),
    .testTarget(name: "LedgerCoreTests", dependencies: ["LedgerCore"]),
    .testTarget(name: "OneLedgerTests", dependencies: ["OneLedger", "LedgerCore"], resources: [.copy("Fixtures")]),
  ], swiftLanguageModes: [.v5]
)
