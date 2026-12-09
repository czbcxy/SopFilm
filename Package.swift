// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "SopFilm",
    defaultLocalization: "zh-Hans",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(name: "FramingCore", targets: ["FramingCore"]),
        .library(name: "CaptureEngine", targets: ["CaptureEngine"]),
        .library(name: "FilmRenderer", targets: ["FilmRenderer"]),
        .executable(name: "SopFilmApp", targets: ["SopFilmApp"])
    ],
    targets: [
        .target(
            name: "FramingCore",
            path: "Sources/FramingCore"
        ),
        .target(
            name: "CaptureEngine",
            dependencies: ["FramingCore"],
            path: "Sources/CaptureEngine"
        ),
        .target(
            name: "FilmRenderer",
            dependencies: ["FramingCore"],
            path: "Sources/FilmRenderer"
        ),
        .executableTarget(
            name: "SopFilmApp",
            dependencies: [
                "FramingCore",
                "CaptureEngine",
                "FilmRenderer"
            ],
            path: "Sources/SopFilmApp"
        ),
        .testTarget(
            name: "SopFilmTests",
            dependencies: [
                "FramingCore",
                "CaptureEngine",
                "FilmRenderer",
                "SopFilmApp"
            ],
            path: "Tests/SopFilmTests"
        )
    ]
)
