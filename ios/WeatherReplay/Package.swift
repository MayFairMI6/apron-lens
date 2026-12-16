// swift-tools-version: 5.9
import PackageDescription
// PROCEDURAL: host-independent core tests; iOS ARKit app is built by Xcode.
let package = Package(name: "WeatherReplayCore", platforms: [.macOS(.v13)], products: [.library(name: "WeatherReplayCore", targets: ["WeatherReplayCore"])], targets: [.target(name: "WeatherReplayCore"), .testTarget(name: "WeatherReplayCoreTests", dependencies: ["WeatherReplayCore"])])
