// swift-tools-version: 6.2
import PackageDescription
let package = Package(name: "LookPalette", platforms: [.macOS(.v26)],
    dependencies: [.package(path: "../../../BOKKI Cam/Packages/CameraLUTKit")],
    targets: [.executableTarget(name: "LookPalette", dependencies: [
        .product(name: "CameraLUTRender", package: "CameraLUTKit")
    ], path: ".", sources: ["main.swift", "OutputSpace.swift", "ColorMath.swift"])])
