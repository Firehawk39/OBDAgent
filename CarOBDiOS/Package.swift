// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "CarOBDiOS",
    platforms: [
        .iOS(.v15)
    ],
    products: [
        .library(
            name: "CarOBDCore",
            targets: ["CarOBDCore"]
        )
    ],
    targets: [
        .target(
            name: "CarOBDCore",
            path: "Sources/CarOBDCore",
            resources: [
                .copy("Resources/dtcdb_obdii.json"),
                .copy("Resources/dtcdb_hyundai_kia.json"),
                .copy("Resources/hyundai_kia_service_routines.json"),
                .copy("Resources/hyundai_kia_actuators.json"),
                .copy("Resources/CustomPIDs")
            ]
        ),
        .testTarget(
            name: "CarOBDCoreTests",
            dependencies: ["CarOBDCore"],
            path: "Tests/CarOBDCoreTests"
        )
    ]
)
