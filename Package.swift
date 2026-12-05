// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "Offhours",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "Offhours",
            path: "Sources/Offhours",
            linkerSettings: [
                .linkedFramework("CoreWLAN"),
                .linkedFramework("CoreLocation"),
            ]
        )
    ]
)
