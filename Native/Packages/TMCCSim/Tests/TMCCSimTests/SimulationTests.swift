import XCTest
@testable import TMCCSim

final class SimulationTests: XCTestCase {
    func testDeployConsumesMRNA() {
        let sim = Simulation(state: SimState(mRNA: 100, currentDose: 20))
        XCTAssertTrue(sim.deploy())
        XCTAssertEqual(sim.state.mRNA, 80, accuracy: 0.001)
        XCTAssertGreaterThan(sim.state.lnpCount, 0)
    }

    func testDeployFailsWithoutMRNA() {
        let sim = Simulation(state: SimState(mRNA: 5, currentDose: 20))
        XCTAssertFalse(sim.deploy())
        XCTAssertEqual(sim.state.mRNA, 5, accuracy: 0.001)
    }

    func testTMCCBand() {
        XCTAssertEqual(TMCCBand.band(for: 0.9), .high)
        XCTAssertEqual(TMCCBand.band(for: 0.5), .medium)
        XCTAssertEqual(TMCCBand.band(for: 0.1), .low)
    }
}
