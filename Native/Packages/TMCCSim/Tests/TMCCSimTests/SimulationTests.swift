import XCTest
@testable import TMCCSim

final class SimulationTests: XCTestCase {
    func testDeployConsumesMRNA() {
        let sim = Simulation(levelIndex: 0)
        let before = sim.state.mRNA
        let cost = sim.state.effectiveDoseCost
        XCTAssertTrue(sim.deploy())
        XCTAssertEqual(sim.state.mRNA, before - cost, accuracy: 0.001)
        XCTAssertGreaterThan(sim.state.lnpCount, 0)
    }

    func testDeployFailsWithoutMRNA() {
        let sim = Simulation(levelIndex: 0)
        sim.setDose(700)
        while sim.state.mRNA >= sim.state.effectiveDoseCost {
            _ = sim.deploy()
        }
        let m = sim.state.mRNA
        XCTAssertFalse(sim.deploy())
        XCTAssertEqual(sim.state.mRNA, m, accuracy: 0.001)
    }

    func testTMCCBand() {
        XCTAssertEqual(TMCCBand.band(for: 0.9), .high)
        XCTAssertEqual(TMCCBand.band(for: 0.5), .medium)
        XCTAssertEqual(TMCCBand.band(for: 0.1), .low)
    }

    func testLNPConvertsToCART() {
        let sim = Simulation(levelIndex: 0)
        XCTAssertTrue(sim.deploy())
        for _ in 0..<70 {
            sim.step(dt: 1.0 / 60.0)
        }
        XCTAssertGreaterThan(sim.state.carTCount, 0)
    }

    func testDoseClamped() {
        let sim = Simulation(levelIndex: 0)
        sim.setDose(5)
        XCTAssertEqual(sim.state.currentDose, 10, accuracy: 0.001)
        sim.setDose(900)
        XCTAssertEqual(sim.state.currentDose, 700, accuracy: 0.001)
    }

    func testEightWorldsFourLevels() {
        XCTAssertEqual(CampaignWorld.worlds.count, 8)
        XCTAssertEqual(CampaignLevel.levelsPerWorld, 4)
        XCTAssertEqual(CampaignLevel.totalLevels, 32)
        XCTAssertEqual(CampaignLevel.campaign.count, 32)

        let first = CampaignLevel.level(at: 0)
        XCTAssertEqual(first.worldIndex, 0)
        XCTAssertEqual(first.levelInWorld, 0)
        XCTAssertEqual(first.stageLabel, "W1-1")
        XCTAssertFalse(first.availableDoses.contains(.targetedLNP))

        let world3 = CampaignLevel.level(at: 8) // W3-1
        XCTAssertEqual(world3.worldIndex, 2)
        XCTAssertTrue(world3.availableDoses.contains(.targetedLNP))

        let boss = CampaignLevel.level(at: 3)
        XCTAssertTrue(boss.isWorldBoss)

        let last = CampaignLevel.level(at: 31)
        XCTAssertTrue(last.isFinal)
        XCTAssertGreaterThan(last.tmccMultiplier, first.tmccMultiplier)
        XCTAssertGreaterThan(last.repopMultiplier, first.repopMultiplier)
    }

    func testTargetedCostsMore() {
        let sim = Simulation(levelIndex: 8) // World 3
        sim.setDose(100)
        sim.setDoseType(.standardLNP)
        let standard = sim.state.effectiveDoseCost
        sim.setDoseType(.targetedLNP)
        XCTAssertGreaterThan(sim.state.effectiveDoseCost, standard)
    }
}
