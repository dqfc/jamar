// swift-tools-version:6.0
// Compiles the app's code on Linux against stand-ins for Apple's frameworks, so
// that most mistakes are found without using a Mac:  cd tools/linux-check && swift build
// "swift run App <folder>" also draws the piano roll and the song view as SVG files.
import PackageDescription

let package = Package(
    name: "LinuxCheck",
    dependencies: [.package(path: "../../JamarKit")],
    targets: [
        .target(name: "UIKit"),
        .target(name: "SwiftUI", dependencies: ["UIKit", "UniformTypeIdentifiers"]),
        .target(name: "AVFoundation"),
        .target(name: "UniformTypeIdentifiers"),
        // App/Model and App/Views are links to the app itself.
        .executableTarget(name: "App", dependencies: ["UIKit", "SwiftUI", "AVFoundation", "UniformTypeIdentifiers", .product(name: "JamarCore", package: "JamarKit")],
                          // Swift's Observation library for Linux misses a symbol that is never used.
                          linkerSettings: [.unsafeFlags(["-Xlinker", "--allow-shlib-undefined"])]),
    ],
    swiftLanguageModes: [.v5]
)
