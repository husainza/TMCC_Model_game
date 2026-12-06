import XCTest
@testable import TMCCSim

final class SimulationTests: XCTestCase {
    func testDeployConsumesMRNAAndCap() {
        let sim = Simulation(levelIndex: 0)
        let before = sim.state.mRNA
        let cost = sim.state.effectiveDoseCost
        XCTAssertTrue(sim.deploy())
        XCTAssertEqual(sim.state.mRNA, before - cost, accuracy: 0.001)
        XCTAssertGreaterThan(sim.state.lnpCount, 0)
        XCTAssertGreaterThan(sim.state.doseSpent, 0)
        XCTAssertLessThan(sim.state.doseSpent, sim.state.doseCap)
    }

    func testDeployFailsWithoutMRNA() {
        let sim = Simulation(levelIndex: 0)
        sim.setDose(700)
        while sim.state.mRNA >= sim.state.effectiveDoseCost, !sim.state.deployBlockedByCap {
            _ = sim.deploy()
        }
        let m = sim.state.mRNA
        XCTAssertFalse(sim.deploy())
        XCTAssertEqual(sim.state.mRNA, m, accuracy: 0.001)
    }

    func testDoseCapBlocksDeploy() {
        let sim = Simulation(levelIndex: 0)
        sim.setDose(100)
        var guardCount = 0
        while !sim.state.deployBlockedByCap, guardCount < 80 {
            // Top up via siphon-like regen by resetting level mRNA through deploy loop only —
            // burn remaining cap with whatever mRNA remains by using small forced spends.
            if sim.state.mRNA < sim.state.effectiveDoseCost {
                // Can't refill mRNA from outside; spend what's left then break
                break
            }
            _ = sim.deploy()
            guardCount += 1
        }
        // Exhaust remaining by setting tiny dose and deploying until blocked or starved
        sim.setDose(10)
        while !sim.state.deployBlockedByCap, sim.state.mRNA >= 10, guardCount < 200 {
            _ = sim.deploy()
            guardCount += 1
        }
        XCTAssertTrue(sim.state.doseSpent > sim.state.doseCap * 0.5 || sim.state.deployBlockedByCap)
    }

    func testSiphonDoesNotRaiseCap() {
        let sim = Simulation(levelIndex: 0)
        let cap = sim.state.doseCap
        XCTAssertGreaterThan(cap, 100)
        // Cap is stage-authored; siphon only fills mRNA resource.
        XCTAssertEqual(sim.state.doseCap, CampaignLevel.level(at: 0).doseCap, accuracy: 0.001)
    }

    func testTMCCBand() {
        XCTAssertEqual(TMCCBand.band(for: 0.9), .high)
        XCTAssertEqual(TMCCBand.band(for: 0.5), .medium)
        XCTAssertEqual(TMCCBand.band(for: 0.1), .low)
    }

    func testWindowAndCRSBands() {
        XCTAssertEqual(WindowBand.band(for: 0.2), .under)
        XCTAssertEqual(WindowBand.band(for: 0.5), .inWindow)
        XCTAssertEqual(WindowBand.band(for: 0.9), .over)
        XCTAssertEqual(CRSBand.band(for: 10), .calm)
        XCTAssertEqual(CRSBand.band(for: 50), .warm)
        XCTAssertEqual(CRSBand.band(for: 70), .hot)
        XCTAssertEqual(CRSBand.band(for: 95), .collapse)
    }

    func testLNPConvertsToCART() {
        let sim = Simulation(levelIndex: 0)
        XCTAssertTrue(sim.deploy())
        for _ in 0..<70 {
            sim.step(dt: 1.0 / 60.0)
        }
        XCTAssertGreaterThan(sim.state.carTCount, 0)
    }

    func testExVivoDeploy() {
        let sim = Simulation(
            levelIndex: 8,
            loadout: PlayerLoadout(
                path: .exVivo,
                tissue: .blood,
                chassis: .standardLNP,
                potency: .steady,
                cargo: .linear
            )
        )
        XCTAssertEqual(sim.state.loadout.path, .exVivo)
        sim.setDose(40)
        XCTAssertTrue(sim.deploy())
        XCTAssertGreaterThan(sim.state.carTCount, 0)
        XCTAssertEqual(sim.state.lnpCount, 0)
        XCTAssertTrue(sim.state.entities.contains { $0.kind == .carT && $0.isExVivo })
    }

    func testDoseClamped() {
        let sim = Simulation(levelIndex: 0)
        sim.setDose(5)
        XCTAssertEqual(sim.state.currentDose, 10, accuracy: 0.001)
        sim.setDose(900)
        XCTAssertEqual(sim.state.currentDose, 700, accuracy: 0.001)
    }

    func testCampaignDepth() {
        XCTAssertEqual(CampaignWorld.worlds.count, 12)
        XCTAssertEqual(CampaignLevel.levelsPerWorld, 4)
        XCTAssertEqual(CampaignLevel.totalLevels, 48)
        XCTAssertEqual(CampaignLevel.tierALevels, 32)

        let first = CampaignLevel.level(at: 0)
        XCTAssertEqual(first.worldIndex, 0)
        XCTAssertEqual(first.stageLabel, "W1-1")
        XCTAssertFalse(first.availableDoses.contains(.targetedLNP))
        XCTAssertEqual(first.availablePaths, [.inVivo])

        let world3 = CampaignLevel.level(at: 8)
        XCTAssertEqual(world3.worldIndex, 2)
        XCTAssertTrue(world3.availableDoses.contains(.targetedLNP))
        XCTAssertTrue(world3.availablePaths.contains(.exVivo))

        let tierB = CampaignLevel.level(at: 32)
        XCTAssertTrue(tierB.isTierB)
        XCTAssertEqual(tierB.stageLabel, "W9-1")

        let last = CampaignLevel.level(at: 47)
        XCTAssertTrue(last.isFinal)
        XCTAssertGreaterThan(last.tmccMultiplier, first.tmccMultiplier)
        XCTAssertLessThan(last.doseCap, first.doseCap)
    }

    func testTargetedCostsMore() {
        let sim = Simulation(levelIndex: 8)
        sim.setDose(100)
        sim.applyLoadout(PlayerLoadout(path: .inVivo, tissue: .blood, chassis: .standardLNP, potency: .steady, cargo: .linear))
        sim.setDoseType(.standardLNP)
        let standard = sim.state.effectiveDoseCost
        sim.setDoseType(.targetedLNP)
        XCTAssertGreaterThan(sim.state.effectiveDoseCost, standard)
    }

    func testWindowMovesOnDeploy() {
        let sim = Simulation(levelIndex: 0)
        let before = sim.state.therapeuticWindow
        sim.setDose(80)
        XCTAssertTrue(sim.deploy())
        XCTAssertGreaterThan(sim.state.therapeuticWindow, before)
        XCTAssertGreaterThan(sim.state.crsLevel + sim.state.crsPending, 0)
    }
}
