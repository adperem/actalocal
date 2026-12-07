// swift-tools-version: 6.2
import PackageDescription

// Adaptadores de los motores de IA local detrás de los protocolos de ActaCore.
// Hito 1: WhisperKit (Transcriptor). Después: SpeechAnalyzer (Transcriptor) y MLX (GeneradorTexto).
// Cada dependencia remota va con versión exacta y está en docs/dependencias-permitidas.json,
// incluidas las transitivas (argmax-oss-swift trae swift-argument-parser, que solo usa su CLI).
let package = Package(
    name: "ActaMotores",
    defaultLocalization: "es",
    platforms: [
        .iOS(.v26),
        .macOS(.v26),
    ],
    products: [
        .library(name: "ActaMotores", targets: ["ActaMotores"]),
    ],
    dependencies: [
        .package(path: "../ActaCore"),
        .package(url: "https://github.com/argmaxinc/argmax-oss-swift", exact: "1.1.1"),
    ],
    targets: [
        .target(
            name: "ActaMotores",
            dependencies: [
                .product(name: "ActaCore", package: "ActaCore"),
                .product(name: "WhisperKit", package: "argmax-oss-swift"),
            ],
            swiftSettings: [
                .swiftLanguageMode(.v6),
            ]
        ),
        .testTarget(
            name: "ActaMotoresTests",
            dependencies: [
                "ActaMotores",
                .product(name: "ActaCore", package: "ActaCore"),
                .product(name: "WhisperKit", package: "argmax-oss-swift"),
            ],
            resources: [
                .copy("Fixtures"),
            ],
            swiftSettings: [
                .swiftLanguageMode(.v6),
            ]
        ),
    ]
)
