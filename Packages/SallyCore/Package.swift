// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "SallyCore",
    platforms: [.iOS(.v26), .macOS(.v15)],
    products: [
        .library(name: "SallyCore", targets: ["SallyCore"])
    ],
    targets: [
        .target(name: "SallyCore"),
        .testTarget(
            name: "SallyCoreTests",
            dependencies: ["SallyCore"],
            resources: [.copy("Fixtures")]
        ),
    ],
    swiftLanguageModes: [.v6]
)
