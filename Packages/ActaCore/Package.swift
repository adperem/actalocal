// swift-tools-version: 6.2
import PackageDescription

// Lógica pura de ActaLocal: plantillas, prompts, validación de actas, WER.
// Sin UIKit ni SwiftUI para que se pruebe con `swift test` en macOS.
// Sin dependencias externas por ahora; GRDB entrará en el Hito 3 (ver docs/dependencias-permitidas.json).
let package = Package(
    name: "ActaCore",
    defaultLocalization: "es",
    platforms: [
        .iOS(.v26),
        .macOS(.v26),
    ],
    products: [
        .library(name: "ActaCore", targets: ["ActaCore"]),
    ],
    targets: [
        .target(
            name: "ActaCore",
            resources: [
                .copy("Resources/plantillas"),
            ],
            swiftSettings: [
                .swiftLanguageMode(.v6),
            ]
        ),
        .testTarget(
            name: "ActaCoreTests",
            dependencies: ["ActaCore"],
            resources: [
                .copy("Fixtures"),
            ],
            swiftSettings: [
                .swiftLanguageMode(.v6),
            ]
        ),
    ]
)
