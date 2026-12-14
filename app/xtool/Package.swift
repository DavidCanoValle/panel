// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Jornada",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [.library(name: "Jornada", targets: ["Jornada"])],
    targets: [.target(name: "Jornada")]
)
