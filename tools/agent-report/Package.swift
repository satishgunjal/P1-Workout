// swift-tools-version: 5.9
//
// 11c-report — turns raw golden-run JSON (GoldenRunRecord, written by the Build 11c harness) into a readable
// per-run report with COST. Standalone, like `tools/agent-benchmark`: OUTSIDE the FitLog Xcode project, not in
// the gate. It reads JSON only — no model call, no key, no network, no gate spend. Prices live HERE (the
// report), NOT in AgentConfiguration — the app's single-price Build 6 decision is untouched.
import PackageDescription

let package = Package(
    name: "agent-report",
    platforms: [.macOS(.v13)],
    targets: [
        .executableTarget(name: "agent-report", path: "Sources/agent-report")
    ]
)
