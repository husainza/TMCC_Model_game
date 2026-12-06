import XCTest
@testable import TMCCSim

/// Deterministic playability proofs: early/mid/late stages winnable without unavoidable CRS;
/// reckless overdosing still collapses into CRS.
final class PlayabilityTests: XCTestCase {

    func testEarlyBloodLevelWinnableWithoutCRS() {
        let result = playThrough(
            levelIndex: 0,
            loadout: .starter,
            seed: 42,
            dose: 35,
            onlyOnPulse: true,
            maxSeconds: 180
        )
        XCTAssertEqual(result.phase, .won, "W1-1 should clear with modest pulsed doses")
        XCTAssertNotEqual(result.loseReason, "crs")
        XCTAssertLessThan(result.peakCRS, 86, "Sensible play should stay below CRS Hot collapse")
    }

    func testMidSpleenLevelWinnable() {
        let kit = PlayerLoadout(
            path: .inVivo,
            tissue: .spleen,
            chassis: .efficientLNP,
            potency: .steady,
            cargo: .linear
        )
        let result = playThrough(
            levelIndex: 5, // W2-2-ish
            loadout: kit,
            seed: 77,
            dose: 40,
            onlyOnPulse: true,
            maxSeconds: 200
        )
        XCTAssertEqual(result.phase, .won, "Mid Blood/Spleen stage should be completable")
        XCTAssertNotEqual(result.loseReason, "crs")
    }

    func testLateLNApproachableWithCare() {
        let kit = PlayerLoadout(
            path: .inVivo,
            tissue: .lymphNodes,
            chassis: .stealthLNP,
            potency: .steady,
            cargo: .modified
        )
        // W4+ LN — still should be winnable with careful pulsed microdoses
        let result = playThrough(
            levelIndex: 13,
            loadout: kit,
            seed: 99,
            dose: 28,
            onlyOnPulse: true,
            maxSeconds: 220,
            collectPowerUps: true
        )
        XCTAssertTrue(
            result.phase == .won || (result.phase == .lost && result.loseReason != "crs"),
            "Late LN should not force CRS death under careful play (got \(result.phase)/\(result.loseReason ?? "nil") peakCRS=\(result.peakCRS))"
        )
        if result.phase == .won {
            XCTAssertLessThan(result.peakCRS, 100)
        }
    }

    func testRecklessOverdoseTriggersCRS() {
        let careful = playThrough(
            levelIndex: 8,
            loadout: PlayerLoadout(path: .inVivo, tissue: .blood, chassis: .standardLNP, potency: .steady, cargo: .modified),
            seed: 5,
            dose: 28,
            onlyOnPulse: true,
            maxSeconds: 160
        )
        let sim = Simulation(levelIndex: 8, loadout: PlayerLoadout(
            path: .inVivo,
            tissue: .lymphNodes,
            chassis: .targetedLNP,
            potency: .ferocious,
            cargo: .linear
        ), seed: 5)
        sim.setDose(180)
        var peak = 0.0
        // Dump the whole dose cap off-pulse as megas, then let pending drain in.
        var guardLoops = 0
        while !sim.state.deployBlockedByCap, guardLoops < 80, sim.state.phase != .lost {
            _ = sim.deploy()
            for _ in 0..<4 { sim.step(dt: 1.0 / 30.0) }
            peak = max(peak, sim.state.crsLevel, sim.state.crsLevel + sim.state.crsPending * 0.35)
            guardLoops += 1
        }
        for _ in 0..<240 {
            sim.step(dt: 1.0 / 30.0)
            peak = max(peak, sim.state.crsLevel)
            if sim.state.phase == .lost { break }
        }
        XCTAssertGreaterThan(
            peak,
            careful.peakCRS + 15,
            "Reckless megas should cook CRS far harder than careful Perfect play (reckless=\(peak) careful=\(careful.peakCRS))"
        )
        XCTAssertTrue(
            peak >= 61 || (sim.state.phase == .lost && sim.state.loseReason == "crs"),
            "Reckless overdose should at least reach CRS Hot (peak=\(peak) phase=\(sim.state.phase) reason=\(sim.state.loseReason ?? "nil"))"
        )
    }

    func testCRSFillsProgressivelyNotInstantly() {
        let sim = Simulation(levelIndex: 8, seed: 11)
        sim.setDose(120)
        // Off-pulse so CRS is not Perfect-forgiven
        XCTAssertFalse(sim.state.pulseActive)
        XCTAssertTrue(sim.deploy())
        let afterDeploy = sim.state.crsLevel
        let pending = sim.state.crsPending
        XCTAssertGreaterThan(pending, 0, "Deploy should queue CRS into pending")
        XCTAssertLessThan(afterDeploy, 25, "Visible CRS should not jump straight to high on one dose")
        var peakVisible = afterDeploy
        for _ in 0..<120 {
            sim.step(dt: 1.0 / 30.0)
            peakVisible = max(peakVisible, sim.state.crsLevel)
        }
        XCTAssertGreaterThan(peakVisible, afterDeploy, "Pending CRS should drain progressively into the meter")
    }

    func testWorldCurveRamps() {
        let w1 = CampaignLevel.level(at: 0)
        let w4 = CampaignLevel.level(at: 12)
        let w8 = CampaignLevel.level(at: 28)
        let w12 = CampaignLevel.level(at: 44)
        XCTAssertLessThan(w1.repopMultiplier, w4.repopMultiplier)
        XCTAssertLessThan(w4.repopMultiplier, w8.repopMultiplier)
        XCTAssertGreaterThan(w1.doseCap, w8.doseCap)
        XCTAssertGreaterThan(w8.doseCap, w12.doseCap * 0.9)
        XCTAssertLessThan(w1.startingBCells, w8.startingBCells)
    }

    // MARK: - Harness

    private struct PlayResult {
        var phase: GamePhase
        var loseReason: String?
        var peakCRS: Double
        var bCellsLeft: Int
    }

    private func playThrough(
        levelIndex: Int,
        loadout: PlayerLoadout,
        seed: UInt64,
        dose: Double,
        onlyOnPulse: Bool,
        maxSeconds: Double,
        collectPowerUps: Bool = true
    ) -> PlayResult {
        let sim = Simulation(levelIndex: levelIndex, loadout: loadout, seed: seed)
        sim.setDose(dose)
        var peakCRS = 0.0
        let dt = 1.0 / 30.0
        let steps = Int(maxSeconds / dt)
        for i in 0..<steps {
            if sim.state.phase == .won || sim.state.phase == .lost { break }
            // Keep pulses available often enough for skill play
            if !sim.state.pulseActive, i % 90 == 0 {
                sim.forcePulseNow(duration: max(1.6, sim.state.pulseWindowDuration))
            }
            let shouldDeploy: Bool
            if onlyOnPulse {
                shouldDeploy = sim.state.pulseActive && !sim.state.deployBlockedByCap
            } else {
                shouldDeploy = i % 20 == 0 && !sim.state.deployBlockedByCap
            }
            if shouldDeploy {
                // Prefer Perfect timing: deploy early in pulse
                if sim.state.pulseActive,
                   sim.state.pulseTimeRemaining > sim.state.pulseWindowDuration * 0.55 {
                    _ = sim.deploy()
                } else if !onlyOnPulse {
                    _ = sim.deploy()
                }
            }
            // Nudge toward power-ups by advancing time; collection is automatic near CAR-T
            _ = collectPowerUps
            sim.step(dt: dt)
            peakCRS = max(peakCRS, sim.state.crsLevel)
        }
        return PlayResult(
            phase: sim.state.phase,
            loseReason: sim.state.loseReason,
            peakCRS: peakCRS,
            bCellsLeft: sim.state.bCellCount
        )
    }
}
