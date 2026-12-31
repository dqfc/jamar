// swift-tools-version:6.0
// Everything of Jamar that is not user interface. It also builds and runs on
// Linux, so it can be tested without a Mac: swift test
import PackageDescription

let package = Package(
    name: "JamarKit",
    platforms: [.iOS(.v18), .macOS(.v14)],
    products: [.library(name: "JamarCore", targets: ["JamarCore"])],
    targets: [
        // The sound engine, in C++ because it runs on the audio thread.
        .target(name: "CEngine",
                exclude: ["stb_vorbis.inc"],
                cxxSettings: [.unsafeFlags(["-O3", "-ffast-math", "-fno-finite-math-only"])]),
        // LAME 3.100, which writes the MP3 files (LGPL).
        .target(name: "CLame",
                cSettings: [.define("HAVE_CONFIG_H"), .headerSearchPath("."), .unsafeFlags(["-O2", "-w"])]),
        .target(name: "JamarCore", dependencies: ["CEngine", "CLame"]),
        .testTarget(name: "JamarCoreTests", dependencies: ["JamarCore", "CEngine"]),
    ],
    swiftLanguageModes: [.v5],
    cxxLanguageStandard: .cxx17
)
