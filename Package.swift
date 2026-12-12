// swift-tools-version:5.9
import PackageDescription

// Platform-independent core: model, recurrence, engine protocol, scheduler, mock.
// The iOS app target (SwiftUI, AlarmKit, UNUserNotificationCenter) is added in M2/M3
// and must not leak into this module.
let package = Package(
    name: "StrawTrueAlarm",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "StrawTrueAlarmCore", targets: ["StrawTrueAlarmCore"]),
    ],
    targets: [
        .target(name: "StrawTrueAlarmCore"),
        .testTarget(
            name: "StrawTrueAlarmCoreTests",
            dependencies: ["StrawTrueAlarmCore"]
        ),
    ]
)
