// swift-tools-version: 5.9
import PackageDescription

/// Runs Rave Bunny's downloaded voice file. `fetch-onnxruntime.sh` puts Microsoft's library here first.
let package = Package(
    name: "BunnySpeech",
    platforms: [.iOS(.v17)],
    products: [.library(name: "BunnySpeech", targets: ["BunnySpeech"])],
    targets: [
        .binaryTarget(name: "onnxruntime", path: "onnxruntime.xcframework"),
        .target(name: "BunnySpeech", dependencies: ["onnxruntime"], linkerSettings: [.linkedLibrary("c++"), .linkedLibrary("z"), .linkedLibrary("sqlite3"), .linkedFramework("Foundation"), .linkedFramework("CoreML")]),
    ],
    cxxLanguageStandard: .cxx17
)
