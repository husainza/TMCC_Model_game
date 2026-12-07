import Foundation
import TMCCSim

/// Career state for the Research & Discovery Simulator (primary loop).
@MainActor
final class ResearchSession: ObservableObject {
    private static let careerKey = "cart.researchCareer.v1"
    static let boardingKey = "cart.researchBoardingCompleted"

    struct Career: Codable {
        var programIndex = 0
        var funding = DiscoveryProgram.all[0].funding
        var weeksLeft = DiscoveryProgram.all[0].weeks
        var reputation = 0
        var candidates: [Candidate] = [Candidate(id: "CEL-001", name: "CEL-001")]
        var dossiers: [String: [ExperimentResult]] = [:]
        var candidateCounter = 1
        var sequence = 0
        var stars: [String: Int] = [:]        // program id -> stars
        var hall: [String] = []              // nominated candidate names
        var sandboxUnlocked = false
        var campusEvent: String? = nil
    }

    @Published var career: Career { didSet { save() } }
    @Published var draft: Candidate
    @Published var selectedID: String
    @Published var plan = ExperimentPlan()
    @Published var hypothesis: HypothesisSlot = .delivery
    @Published var lastResult: ExperimentResult?
    @Published var lastVerdict: NominationVerdict?
    @Published var sandboxMode = false
    @Published var onboardingStep: Int? = nil
    @Published var firstExperimentFree = true

    var program: DiscoveryProgram { DiscoveryProgram.all[min(career.programIndex, DiscoveryProgram.all.count - 1)] }
    var dossier: Dossier { Dossier(results: career.dossiers[selectedID] ?? []) }
    var selectedCandidate: Candidate { career.candidates.first { $0.id == selectedID } ?? career.candidates[0] }

    init() {
        var loaded = Career()
        if let data = UserDefaults.standard.data(forKey: Self.careerKey),
           let decoded = try? JSONDecoder().decode(Career.self, from: data), !decoded.candidates.isEmpty {
            loaded = decoded
        }
        if loaded.candidates.isEmpty { loaded.candidates = [Candidate(id: "CEL-001", name: "CEL-001")] }
        let first = loaded.candidates[0]
        career = loaded
        draft = first
        selectedID = first.id
        if !UserDefaults.standard.bool(forKey: Self.boardingKey) { onboardingStep = 0 }
    }

    private func save() {
        if let data = try? JSONEncoder().encode(career) {
            UserDefaults.standard.set(data, forKey: Self.careerKey)
        }
    }

    // MARK: Bench
    func select(_ c: Candidate) { selectedID = c.id; draft = c; lastVerdict = nil }
    func saveDraftAsNewVersion() {
        draft.version += 1
        upsert(draft)
    }
    func applyDraft() { upsert(draft) }
    private func upsert(_ c: Candidate) {
        if let i = career.candidates.firstIndex(where: { $0.id == c.id }) { career.candidates[i] = c }
        else { career.candidates.append(c) }
        selectedID = c.id
    }
    func cloneCandidate() {
        career.candidateCounter += 1
        let name = String(format: "CEL-%03d", career.candidateCounter)
        let clone = selectedCandidate.cloned(name: name)
        career.candidates.append(clone)
        select(clone)
    }
    func newCandidate() {
        career.candidateCounter += 1
        let name = String(format: "CEL-%03d", career.candidateCounter)
        let c = Candidate(id: name, name: name)
        career.candidates.append(c)
        select(c)
    }
    func applyTemplate(_ chassis: DoseType) {
        draft.lnp = ExperimentEngine.template(for: chassis)
    }

    // MARK: Experiments
    var canAfford: Bool { sandboxMode || (career.funding >= plan.fundingCost && career.weeksLeft >= plan.weekCost) }
    func runExperiment() -> ExperimentResult? {
        guard canAfford else { return nil }
        applyDraft()
        let free = firstExperimentFree && onboardingStep != nil
        if !sandboxMode && !free {
            career.funding -= plan.fundingCost
            career.weeksLeft -= plan.weekCost
        }
        if free { firstExperimentFree = false }
        career.sequence += 1
        var p = plan
        if career.candidates.first(where: { $0.id == selectedID })?.car.path == .exVivo { p.doseLevels = max(p.doseLevels, 1) }
        let result = ExperimentEngine.run(candidate: selectedCandidate, plan: p, program: program,
                                          hypothesis: hypothesis, sequence: career.sequence)
        career.dossiers[selectedID, default: []].append(result)
        lastResult = result
        lastVerdict = nil
        maybeCampusEvent()
        return result
    }
    private func maybeCampusEvent() {
        // Light courtyard events: single icon-line encounters (Part 6).
        switch career.sequence % 7 {
        case 3: career.campusEvent = "Journal club: 4-1BB + modified cargo holds day-28 longest."; career.funding += 4
        case 5: career.campusEvent = "Visiting scientist: replicate discount — next study feels cheaper."; career.funding += 3
        case 6: career.campusEvent = "Reagent shortage: shelves restocked, no lasting harm."
        default: break
        }
    }

    // MARK: Nomination / programs
    func nominate() {
        let v = NominationEngine.evaluate(candidate: selectedCandidate, dossier: dossier, program: program)
        lastVerdict = v
        guard v.nominatable else { return }
        let key = String(program.id)
        if (career.stars[key] ?? 0) < v.stars {
            career.stars[key] = v.stars
            career.reputation += v.stars * 10
        }
        if !career.hall.contains(selectedCandidate.name) { career.hall.append(selectedCandidate.name) }
        if program.id == 1 { career.sandboxUnlocked = true }
        if career.programIndex < DiscoveryProgram.all.count - 1 {
            career.programIndex += 1
            let next = programAfter()
            career.funding = next.funding; career.weeksLeft = next.weeks
        }
    }
    private func programAfter() -> DiscoveryProgram { DiscoveryProgram.all[min(career.programIndex, DiscoveryProgram.all.count - 1)] }
    func retryProgram() {
        career.funding = program.funding; career.weeksLeft = program.weeks; career.dossiers = [:]
    }
    var programFailed: Bool { !sandboxMode && (career.weeksLeft <= 0 || career.funding <= 0)
        && !NominationEngine.evaluate(candidate: selectedCandidate, dossier: dossier, program: program).nominatable }
    func compareCandidates() -> [Candidate] { Array(career.candidates.prefix(3)) }
    func dossier(for id: String) -> Dossier { Dossier(results: career.dossiers[id] ?? []) }
    func verdict(for c: Candidate) -> NominationVerdict {
        NominationEngine.evaluate(candidate: c, dossier: dossier(for: c.id), program: program)
    }

    // MARK: Career admin
    func resetCareer() {
        UserDefaults.standard.removeObject(forKey: Self.careerKey)
        career = Career()
        let first = career.candidates[0]
        draft = first; selectedID = first.id; lastResult = nil; lastVerdict = nil
        onboardingStep = 0
    }
    func finishOnboarding() {
        onboardingStep = nil
        UserDefaults.standard.set(true, forKey: Self.boardingKey)
        // The Metal assay is a viewport now; its legacy arcade boarding is superseded.
        UserDefaults.standard.set(true, forKey: "cart.boardingCompleted")
    }
    func replayOnboarding() { onboardingStep = 0 }
}
