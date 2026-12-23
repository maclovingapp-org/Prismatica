// swift-tools-version: 6.2
import PackageDescription

// Prismatica is built as a Swift package and staged into a real .app bundle
// by `script/build_and_run.sh`. Layering:
//
//   ColorEngine      Pure color science + palette generation. Foundation only.
//   PrismaticaCore   Models, persistence, import/export formats, image analysis,
//                    rendering of export artifacts. No SwiftUI.
//   Prismatica       The SwiftUI/AppKit application.
let package = Package(
    name: "Prismatica",
    platforms: [.macOS("26.1")],
    products: [
        .executable(name: "Prismatica", targets: ["Prismatica"]),
        .library(name: "ColorEngine", targets: ["ColorEngine"]),
        .library(name: "PrismaticaCore", targets: ["PrismaticaCore"]),
    ],
    dependencies: [
        .package(url: "https://github.com/maclovingapp-org/macloving-kit", from: "1.0.0"),
    ],
    targets: [
        .target(
            name: "ColorEngine",
            swiftSettings: [.enableUpcomingFeature("ExistentialAny")]
        ),
        .target(
            name: "PrismaticaCore",
            dependencies: ["ColorEngine"],
            swiftSettings: [.enableUpcomingFeature("ExistentialAny")]
        ),
        .executableTarget(
            name: "Prismatica",
            dependencies: [
                "ColorEngine", "PrismaticaCore",
                .product(name: "MaclovingKit", package: "macloving-kit"),
                .product(name: "MaclovingOnboarding", package: "macloving-kit"),
            ],
            swiftSettings: [
                .defaultIsolation(MainActor.self),
                .enableUpcomingFeature("ExistentialAny"),
            ]
        ),
        .testTarget(
            name: "ColorEngineTests",
            dependencies: ["ColorEngine"]
        ),
        .testTarget(
            name: "PrismaticaAppTests",
            dependencies: ["Prismatica", "ColorEngine", "PrismaticaCore"]
        ),
        .testTarget(
            name: "PrismaticaCoreTests",
            dependencies: ["ColorEngine", "PrismaticaCore"],
            resources: [.copy("Fixtures")]
        ),
    ]
)
