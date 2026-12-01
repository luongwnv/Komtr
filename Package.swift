// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "Kompter",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "Kompter",
            path: "Sources/Kompter",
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
