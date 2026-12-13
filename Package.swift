// swift-tools-version: 5.9
import PackageDescription
let package = Package(name: "MarineCore", platforms: [.iOS(.v17), .macOS(.v14)], products: [.library(name: "MarineCore", targets: ["MarineCore"])], targets: [.target(name: "MarineCore", resources: [.process("Resources")]), .testTarget(name: "MarineCoreTests", dependencies: ["MarineCore"], resources: [.process("Resources")])])
