// swift-tools-version: 5.9
//
// THROWAWAY DECISION MACHINERY — NOT SHIPPED APP CODE.
// This package is a standalone benchmark harness used to resolve agent-layer
// open item Q4 (which cloud model to use). It is deliberately OUTSIDE the FitLog
// Xcode project, does NOT import FitLog, and is never wired into the gate.
// See README.md.
import PackageDescription

let package = Package(
    name: "agent-benchmark",
    platforms: [.macOS(.v13)],
    targets: [
        .executableTarget(
            name: "agent-benchmark",
            path: "Sources/agent-benchmark",
            resources: [.process("fixture.json")]
        )
    ]
)
