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
        // Drain mRNA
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

    func testCampaignLevelsProgressEasyToHard() {
        let levels = CampaignLevel.campaign
        XCTAssertEqual(levels.count, 6)
        XCTAssertLessThan(levels[0].tmccMultiplier, levels[5].tmccMultiplier)
        XCTAssertLessThan(levels[0].repopMultiplier, levels[5].repopMultiplier)
        XCTAssertFalse(levels[0].availableDoses.contains(.targetedLNP))
        XCTAssertTrue(levels[2].availableDoses.contains(.targetedLNP))
    }

    func testTargetedCostsMore() {
        let sim = Simulation(levelIndex: 2)
        sim.setDose(100)
        sim.setDoseType(.standardLNP)
        let standard = sim.state.effectiveDoseCost
        sim.setDoseType(.targetedLNP)
        XCTAssertGreaterThan(sim.state.effectiveDoseCost, standard)
    }
}
