// swift-tools-version: 6.0
import PackageDescription

let package = Package(
  name: "AiMonit", defaultLocalization: "en", platforms: [.macOS(.v14)],
  targets: [
    .executableTarget(name: "AiMonit", resources: [.process("en.lproj"), .process("fr.lproj")]),
    .testTarget(name: "AiMonitTests", dependencies: ["AiMonit"]),
  ])
