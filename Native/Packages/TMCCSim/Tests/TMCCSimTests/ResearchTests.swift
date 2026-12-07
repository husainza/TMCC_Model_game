import XCTest
@testable import TMCCSim

final class ResearchTests: XCTestCase {
    private func strongCandidate() -> Candidate {
        var lnp = LNPDesign(fusogenicHelper: true, cholesterolHigh: true, pegPercent: 1.5, sizeNM: 60, ligand: .antiCD5)
        lnp.ionizable = .balanced
        let car = CARDesign(affinity: .medium, hinge: .shortCD8, tm: .cd8, costim: .bb41, cd3: .full, cargo: .modified, path: .inVivo)
        return Candidate(id: "CEL-001", name: "CEL-001", lnp: lnp, car: car)
    }
    private func greedyCandidate() -> Candidate {
        // High affinity + CD28/CD28 + fast lipid + positive charge: potency greed, CRS punished.
        let lnp = LNPDesign(ionizable: .fastRelease, fusogenicHelper: true, pegPercent: 0.5, sizeNM: 130, positiveCharge: true)
        let car = CARDesign(affinity: .high, hinge: .longIgG4, tm: .cd28, costim: .cd28, cd3: .full, cargo: .linear, path: .exVivo)
        return Candidate(id: "CEL-666", name: "CEL-666", lnp: lnp, car: car)
    }
    private func fullDossier(_ c: Candidate, program: DiscoveryProgram) -> Dossier {
        var d = Dossier(); var seq = 0
        for type in [ExperimentType.efficacy, .crs, .biodistribution, .durability, .feasibility] {
            seq += 1
            var plan = ExperimentPlan(); plan.type = type; plan.doseLevels = 3
            d.results.append(ExperimentEngine.run(candidate: c, plan: plan, program: program, sequence: seq))
        }
        return d
    }

    func testDeterministicOutcomes() {
        let p = DiscoveryProgram.all[0]; let c = strongCandidate()
        var plan = ExperimentPlan(); plan.type = .efficacy
        let a = ExperimentEngine.run(candidate: c, plan: plan, program: p, sequence: 1)
        let b = ExperimentEngine.run(candidate: c, plan: plan, program: p, sequence: 1)
        XCTAssertEqual(a.efficacyByDose, b.efficacyByDose)
        XCTAssertEqual(a.crsByDose, b.crsByDose)
        XCTAssertEqual(a.windowRatio, b.windowRatio)
    }

    func testDoseResponseRisesAndCRSWithIt() {
        let p = DiscoveryProgram.all[0]
        var plan = ExperimentPlan(); plan.type = .efficacy
        let r = ExperimentEngine.run(candidate: strongCandidate(), plan: plan, program: p, sequence: 1)
        XCTAssertEqual(r.efficacyByDose.count, 3)
        XCTAssertLessThan(r.efficacyByDose[0], r.efficacyByDose[1])
        XCTAssertLessThan(r.efficacyByDose[1], r.efficacyByDose[2])
        XCTAssertLessThan(r.crsByDose[0], r.crsByDose[2])
        XCTAssertNotNil(r.windowRatio)
    }

    func testSingleDoseWindowUnknownBlocksNomination() {
        let p = DiscoveryProgram.all[0]; let c = strongCandidate()
        var d = Dossier(); var plan = ExperimentPlan(); plan.type = .efficacy; plan.doseLevels = 1
        d.results.append(ExperimentEngine.run(candidate: c, plan: plan, program: p, sequence: 1))
        let v = NominationEngine.evaluate(candidate: c, dossier: d, program: p)
        XCTAssertFalse(v.nominatable)
        XCTAssertTrue(v.missingAxes.contains("window") || v.missingAxes.contains("efficacy"))
    }

    func testSteroidPremedCutsCRS() {
        let p = DiscoveryProgram.all[0]; let c = strongCandidate()
        var off = ExperimentPlan(); off.type = .crs
        var on = off; on.steroidPremed = true
        let rOff = ExperimentEngine.run(candidate: c, plan: off, program: p, sequence: 1)
        let rOn = ExperimentEngine.run(candidate: c, plan: on, program: p, sequence: 1)
        XCTAssertLessThan(rOn.crsByDose.last!, rOff.crsByDose.last!)
    }

    func testStrongCandidateCanNominateProgram1() {
        let p = DiscoveryProgram.all[0]; let c = strongCandidate()
        let v = NominationEngine.evaluate(candidate: c, dossier: fullDossier(c, program: p), program: p)
        XCTAssertTrue(v.nominatable, "score=\(v.score) failing=\(v.failingAxes)")
        XCTAssertGreaterThanOrEqual(v.stars, 2)
    }

    func testGreedyCandidatePunishedOnCRSOrWindow() {
        let p = DiscoveryProgram.all[0]; let c = greedyCandidate()
        let d = fullDossier(c, program: p)
        let v = NominationEngine.evaluate(candidate: c, dossier: d, program: p)
        XCTAssertTrue(!v.nominatable || v.failingAxes.contains("crs") || v.failingAxes.contains("window")
                      || d.topDoseCRS > p.crsCapGrade, "greedy should not cleanly pass: score \(v.score) crs \(d.topDoseCRS)")
    }

    func testEmptyDossierNamesMissingAxesAsIcons() {
        let v = NominationEngine.evaluate(candidate: strongCandidate(), dossier: Dossier(), program: DiscoveryProgram.all[0])
        XCTAssertFalse(v.nominatable)
        XCTAssertEqual(Set(v.missingAxes), Set(["efficacy", "crs", "window", "durability", "coverage"]))
    }

    func testCoverageCompartmentsAndSizeTropism() {
        let p = DiscoveryProgram.all[0]
        var plan = ExperimentPlan(); plan.type = .biodistribution
        let small = ExperimentEngine.run(candidate: strongCandidate(), plan: plan, program: p, sequence: 1) // 60nm
        XCTAssertEqual(small.coverage["blood"], 100)
        XCTAssertNotNil(small.coverage["spleen"]); XCTAssertNotNil(small.coverage["lymphNodes"])
        var bigLNP = LNPDesign(); bigLNP.sizeNM = 130
        let big = ExperimentEngine.run(candidate: Candidate(id: "B", name: "B", lnp: bigLNP), plan: plan, program: p, sequence: 1)
        XCTAssertGreaterThan(big.coverage["spleen"]!, big.coverage["lymphNodes"]!)
    }

    func testCargoPersistenceOrderingReusesKinetics() {
        // Circular (decay ×0.55) persists longer than linear (×1.15).
        XCTAssertGreaterThan(CARDesign(cargo: .circular).persistenceFactor, CARDesign(cargo: .linear).persistenceFactor)
        XCTAssertGreaterThan(CARDesign(costim: .bb41).persistenceFactor, CARDesign(costim: .cd28).persistenceFactor)
    }

    func testExperimentBudgetCosts() {
        var plan = ExperimentPlan(); plan.type = .efficacy
        XCTAssertGreaterThan(plan.fundingCost, ExperimentType.efficacy.fundingCost) // compartments add ◆
        let plain = ExperimentPlan()
        XCTAssertEqual(plain.fundingCost, ExperimentType.potency.fundingCost + 6)
        var rep = plain; rep.replicate2 = true
        XCTAssertGreaterThan(rep.fundingCost, plain.fundingCost)
        XCTAssertLessThan(rep.confidenceWidth, plain.confidenceWidth)
    }

    func testChassisTemplatesExist() {
        for chassis in DoseType.allCases {
            XCTAssertGreaterThan(ExperimentEngine.template(for: chassis).delivery, 0)
        }
        XCTAssertEqual(ExperimentEngine.template(for: .targetedLNP).ligand, .antiCD5)
    }
}
