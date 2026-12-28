import Foundation

// SIMULATOR-ONLY (data safety, 2026-10-04), like `CoachUITestState`: compiled out on a device and in Release.
#if DEBUG && targetEnvironment(simulator)
/// The sets card's UI-test state (feature "coach-cards-whole-request", slice 4, `-uitestCoachSetsCard`): its fixture
/// answer and the card it seeds — ONE pending sets card with two blocks, Bench Press (Flat, Barbell): a warm-up, two
/// working sets and one with RIR 2; then Dip: a bodyweight set and one with added weight. Its text is built by the REAL
/// words (`AgentSetsCardWords.cardText`) in the display unit the app reads — never a literal — with loads that read as
/// whole numbers in that unit. Nothing is seeded in the store: the card's session id names no workout, and the test
/// never taps Confirm.
extension CoachUITestState {

    /// ⚠️ FIXTURE ONLY. The settled answer the sets card sits under. No figure, no unit.
    static let setsCardAnswerDoNotCopy = "Here are your sets — confirm below."

    /// The pending sets card, its text in `displayUnit` ("lbs" or "kg").
    static func setsCardProposal(displayUnit: String) -> WriteProposal {
        let inLbs = displayUnit == "lbs"
        // A load that reads as a whole number in the display unit: `lbs` pounds, or `kg` kilograms.
        func load(lbs: Double, kg: Double) -> Double { UnitConversion.fromDisplay(inLbs ? lbs : kg, unit: displayUnit) }
        let session = UUID().uuidString
        let bench = "bench_press|angle=flat|equipment=barbell"
        func set(_ exerciseID: String, _ key: String, reps: Int, rir: Int? = nil, kind: String = "working",
                 loadKg: Double) -> LogSetArgs {
            LogSetArgs(sessionID: session, exerciseID: exerciseID, variationKey: key, reps: reps, rir: rir,
                       setKind: kind, loadKg: loadKg)
        }
        let sets = [
            set("bench_press", bench, reps: 5, kind: "warmup", loadKg: load(lbs: 95, kg: 40)),
            set("bench_press", bench, reps: 5, loadKg: load(lbs: 135, kg: 60)),
            set("bench_press", bench, reps: 5, loadKg: load(lbs: 135, kg: 60)),
            set("bench_press", bench, reps: 5, rir: 2, loadKg: load(lbs: 135, kg: 60)),
            set("dip", "dip", reps: 8, loadKg: 0),
            set("dip", "dip", reps: 6, loadKg: load(lbs: 25, kg: 10)),
        ]
        return WriteProposal(command: .logSets, payload: .logSets(LogSetsArgs(sessionID: session, sets: sets)),
                             summary: AgentSetsCardWords.cardText(sets: sets, displayUnit: displayUnit))
    }
}
#endif
