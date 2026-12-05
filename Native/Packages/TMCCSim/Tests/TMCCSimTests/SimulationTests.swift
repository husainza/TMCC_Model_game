import XCTest
@testable import TMCCSim

final class SimulationTests: XCTestCase {
    func testDeployConsumesMRNA() {
        let sim = Simulation(state: SimState(mRNA: 100, currentDose: 20, entities: [], nextEntityID: 1))
        // Fresh sim seeds B-cells in init if empty — reset mRNA after.
        sim.reset()
        var s = sim.state
        s.mRNA = 100
        s.currentDose = 20
        // Use deploy path on a controlled sim
        let controlled = Simulation(state: SimState(mRNA: 100, currentDose: 20, bCellCount: 0, entities: [
            Entity(id: 1, kind: .bCell, position: .init(100, 100), radius: 10, life: 100)
        ], nextEntityID: 2))
        XCTAssertTrue(controlled.deploy())
        XCTAssertEqual(controlled.state.mRNA, 80, accuracy: 0.001)
        XCTAssertGreaterThan(controlled.state.lnpCount, 0)
    }

    func testDeployFailsWithoutMRNA() {
        let sim = Simulation(state: SimState(mRNA: 5, currentDose: 20, entities: [
            Entity(id: 1, kind: .bCell, position: .init(100, 100), radius: 10, life: 100)
        ], nextEntityID: 2))
        XCTAssertFalse(sim.deploy())
        XCTAssertEqual(sim.state.mRNA, 5, accuracy: 0.001)
    }

    func testTMCCBand() {
        XCTAssertEqual(TMCCBand.band(for: 0.9), .high)
        XCTAssertEqual(TMCCBand.band(for: 0.5), .medium)
        XCTAssertEqual(TMCCBand.band(for: 0.1), .low)
    }

    func testLNPConvertsToCART() {
        let sim = Simulation(state: SimState(mRNA: 200, currentDose: 20, entities: [
            Entity(id: 1, kind: .bCell, position: .init(500, 300), radius: 10, life: 100)
        ], nextEntityID: 2))
        XCTAssertTrue(sim.deploy())
        XCTAssertGreaterThan(sim.state.lnpCount, 0)
        // Step past conversion delay (~0.85s)
        for _ in 0..<70 {
            sim.step(dt: 1.0 / 60.0)
        }
        XCTAssertGreaterThan(sim.state.carTCount, 0)
    }

    func testDoseClamped() {
        let sim = Simulation()
        sim.setDose(5)
        XCTAssertEqual(sim.state.currentDose, 10, accuracy: 0.001)
        sim.setDose(900)
        XCTAssertEqual(sim.state.currentDose, 700, accuracy: 0.001)
    }
}
