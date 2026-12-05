import Foundation

/// Pure-Swift battle simulation. Scaffold only — step/deploy are stubs until Phase 2.
public final class Simulation: @unchecked Sendable {
    public private(set) var state: SimState

    public init(state: SimState = SimState()) {
        self.state = state
    }

    /// Advance simulation by `dt` seconds. No entity logic yet.
    public func step(dt: Double) {
        guard state.phase != .won, state.phase != .lost else { return }
        state.elapsedSeconds += max(0, dt)
        if state.phase == .loading, state.elapsedSeconds > 0 {
            state.phase = .depleting
        }
        // Placeholder: TMCC tracks B-cell burden (prototype: high burden → high clearance).
        let burden = Double(state.bCellCount) / 100.0
        state.tmccLevel = min(1, max(0, burden))
    }

    /// Attempt a dose deploy. Returns false when mRNA is insufficient.
    @discardableResult
    public func deploy() -> Bool {
        let dose = state.currentDose
        guard state.mRNA >= dose else { return false }
        state.mRNA -= dose
        // Real LNP spawn count comes later; stub records intent only.
        let planned = max(1, Int(dose / 10))
        state.lnpCount += planned
        return true
    }

    public func setDose(_ dose: Double) {
        state.currentDose = min(700, max(10, dose))
    }

    public func reset() {
        state = SimState()
    }
}
