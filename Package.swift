// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "Komtr",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "Komtr",
            path: "Sources/Komtr",
            linkerSettings: [
                .linkedFramework("IOKit"),
                .linkedFramework("AppKit"),
                .linkedFramework("SystemConfiguration"),
                .linkedFramework("ServiceManagement"),
                .linkedFramework("Network"),
            ]
        )
    ]
)
