import Foundation
import simd

/// Pure-Swift battle simulation: dose → deploy LNP → CAR-T hunt → TMCC → score/phases → win/lose.
public final class Simulation: @unchecked Sendable {
    public private(set) var state: SimState
    private var conversionQueue: [(dueAt: Double, ids: [UInt32])] = []
    private var rng = SystemRandomNumberGenerator()

    public init(state: SimState = SimState()) {
        self.state = state
        if self.state.entities.isEmpty {
            seedBCells(count: 100)
            refreshCounts()
        }
    }

    /// Advance simulation by `dt` seconds.
    public func step(dt: Double) {
        guard !state.isPaused else { return }
        guard state.phase != .won, state.phase != .lost else { return }

        let clamped = min(0.05, max(0, dt))
        state.elapsedSeconds += clamped
        state.shake = max(0, state.shake - Float(clamped) * 4)

        if state.phase == .loading, state.elapsedSeconds > 0.4 {
            state.phase = .depleting
            state.banner = "Hunt the B-cell burden"
        }

        convertPendingLNPs()
        updateEntities(dt: Float(clamped))
        repopulateBCells(dt: Float(clamped))
        regenerateMRNA(dt: clamped)
        updateTMCC()
        updatePhases()
        decayCombo()
        pruneSparks()
        refreshCounts()
        evaluateEndConditions()

        if state.elapsedSeconds > 2, state.banner == "Hunt the B-cell burden" {
            state.banner = nil
        }
    }

    /// Attempt a dose deploy. Returns false when mRNA is insufficient or game over.
    @discardableResult
    public func deploy() -> Bool {
        guard !state.isPaused else { return false }
        guard state.phase != .won, state.phase != .lost else { return false }
        let dose = state.currentDose
        guard state.mRNA >= dose else { return false }

        state.mRNA -= dose
        let count = min(80, max(1, Int(dose / 10)))
        var ids: [UInt32] = []
        ids.reserveCapacity(count)

        let center = state.worldSize * 0.5
        for _ in 0..<count {
            let offset = SIMD2<Float>(
                Float.random(in: -80...80, using: &rng),
                Float.random(in: -60...60, using: &rng)
            )
            let pos = clamp(center + offset)
            let vel = SIMD2<Float>(
                Float.random(in: -40...40, using: &rng),
                Float.random(in: -40...40, using: &rng)
            )
            let id = nextID()
            let entity = Entity(
                id: id,
                kind: .lnp,
                position: pos,
                velocity: vel,
                radius: 7,
                life: 100
            )
            state.entities.append(entity)
            ids.append(id)
        }

        // Convert LNPs → CAR-T after a short expression delay (prototype ~0.8s feel).
        conversionQueue.append((dueAt: state.elapsedSeconds + 0.85, ids: ids))
        state.shake = min(1.2, state.shake + 0.35)
        state.banner = "LNP deployed"
        refreshCounts()
        return true
    }

    public func setDose(_ dose: Double) {
        state.currentDose = min(700, max(10, dose))
    }

    public func togglePause() {
        guard state.phase != .won, state.phase != .lost else { return }
        state.isPaused.toggle()
        state.banner = state.isPaused ? "Paused" : nil
    }

    public func reset() {
        state = SimState()
        conversionQueue.removeAll()
        seedBCells(count: 100)
        refreshCounts()
        state.banner = "Select dose · Deploy LNPs"
    }

    public func renderSnapshot() -> RenderSnapshot {
        var sprites: [RenderSprite] = []
        sprites.reserveCapacity(state.entities.count)
        var links: [HuntLink] = []

        for entity in state.entities where entity.isAlive {
            let color = color(for: entity)
            let energy: Float
            switch entity.kind {
            case .carT: energy = 0.55 + 0.45 * (1 - Float(entity.killCount) / Float(max(1, entity.maxKills)))
            case .lnp: energy = 0.7 + 0.3 * sin(entity.age * 8)
            case .bCell: energy = 0.45 + 0.2 * sin(entity.age * 3 + Float(entity.id))
            case .spark: energy = entity.alpha
            }
            sprites.append(
                RenderSprite(
                    position: entity.position,
                    radius: entity.radius * (entity.kind == .spark ? (0.4 + entity.alpha) : 1),
                    color: SIMD4(color.x, color.y, color.z, entity.alpha),
                    kind: Float(entity.kind.rawValue),
                    energy: energy
                )
            )

            if entity.kind == .carT, let tid = entity.targetID,
               let target = state.entities.first(where: { $0.id == tid && $0.isAlive }) {
                links.append(HuntLink(from: entity.position, to: target.position))
            }
        }

        return RenderSnapshot(
            sprites: sprites,
            links: links,
            tmccLevel: Float(state.tmccLevel),
            shake: state.shake,
            worldSize: state.worldSize
        )
    }

    // MARK: - Internals

    private func nextID() -> UInt32 {
        defer { state.nextEntityID &+= 1 }
        return state.nextEntityID
    }

    private func seedBCells(count: Int) {
        for _ in 0..<count {
            let pos = SIMD2<Float>(
                Float.random(in: 40...(state.worldSize.x - 40), using: &rng),
                Float.random(in: 40...(state.worldSize.y - 40), using: &rng)
            )
            let vel = SIMD2<Float>(
                Float.random(in: -18...18, using: &rng),
                Float.random(in: -18...18, using: &rng)
            )
            state.entities.append(
                Entity(
                    id: nextID(),
                    kind: .bCell,
                    position: pos,
                    velocity: vel,
                    radius: 10,
                    life: 100
                )
            )
        }
    }

    private func convertPendingLNPs() {
        guard !conversionQueue.isEmpty else { return }
        var remaining: [(dueAt: Double, ids: [UInt32])] = []
        for item in conversionQueue {
            if state.elapsedSeconds >= item.dueAt {
                var converted = 0
                for id in item.ids {
                    guard let idx = state.entities.firstIndex(where: { $0.id == id && $0.kind == .lnp && $0.isAlive }) else {
                        continue
                    }
                    let pos = state.entities[idx].position
                    state.entities[idx].life = 0
                    let vel = SIMD2<Float>(
                        Float.random(in: -30...30, using: &rng),
                        Float.random(in: -30...30, using: &rng)
                    )
                    state.entities.append(
                        Entity(
                            id: nextID(),
                            kind: .carT,
                            position: pos,
                            velocity: vel,
                            radius: 14,
                            life: 150
                        )
                    )
                    converted += 1
                }
                if converted > 0 {
                    state.banner = "CAR-T expressed"
                    state.shake = min(1.5, state.shake + 0.25)
                }
            } else {
                remaining.append(item)
            }
        }
        conversionQueue = remaining
    }

    private func updateEntities(dt: Float) {
        let w = state.worldSize
        let tmcc = Float(state.tmccLevel)

        for i in state.entities.indices {
            guard state.entities[i].isAlive else { continue }
            state.entities[i].age += dt

            switch state.entities[i].kind {
            case .lnp:
                drift(&state.entities[i], dt: dt, speedScale: 1)
                bounce(&state.entities[i], world: w)
                state.entities[i].life -= 12 * dt

            case .bCell:
                drift(&state.entities[i], dt: dt, speedScale: 0.7)
                bounce(&state.entities[i], world: w)

            case .carT:
                hunt(index: i, dt: dt)
                bounce(&state.entities[i], world: w)
                // TMCC clearance + natural decay (ported from prototype feel).
                state.entities[i].life -= (tmcc * 24 + 3) * dt

            case .spark:
                state.entities[i].position += state.entities[i].velocity * dt
                state.entities[i].life -= 90 * dt
            }
        }

        // Drop dead non-sparks after releasing targets.
        for i in state.entities.indices where state.entities[i].kind == .carT && !state.entities[i].isAlive {
            if let tid = state.entities[i].targetID,
               let bi = state.entities.firstIndex(where: { $0.id == tid }) {
                // Target released implicitly when hunter is gone.
                _ = bi
            }
            state.entities[i].targetID = nil
        }
    }

    private func hunt(index: Int, dt: Float) {
        var hunter = state.entities[index]
        guard hunter.killCount < hunter.maxKills else {
            hunter.life = 0
            state.entities[index] = hunter
            return
        }

        if hunter.targetID == nil || !isValidTarget(hunter.targetID) {
            hunter.targetID = findTarget(for: hunter)
        }

        if let tid = hunter.targetID,
           let ti = state.entities.firstIndex(where: { $0.id == tid && $0.isAlive }) {
            let target = state.entities[ti]
            let delta = target.position - hunter.position
            let dist = simd_length(delta)
            let speed: Float = 160
            if dist > 4 {
                hunter.position += (delta / max(dist, 0.001)) * speed * dt
            }
            if dist < hunter.radius + target.radius {
                // Kill B-cell
                state.entities[ti].life = 0
                spawnSparks(at: target.position, colorHint: .bCell)
                hunter.killCount += 1
                state.totalKills += 1
                state.combo += 1
                state.lastKillTime = state.elapsedSeconds
                state.score += 100 * (1 + Double(state.combo) * 0.1)
                state.shake = min(1.8, state.shake + 0.2)
                if hunter.killCount >= hunter.maxKills {
                    hunter.life = 0
                    spawnSparks(at: hunter.position, colorHint: .carT)
                } else {
                    hunter.targetID = nil
                }
            }
        } else {
            drift(&hunter, dt: dt, speedScale: 1.2)
        }

        state.entities[index] = hunter
    }

    private func isValidTarget(_ id: UInt32?) -> Bool {
        guard let id else { return false }
        return state.entities.contains { $0.id == id && $0.kind == .bCell && $0.isAlive }
    }

    private func findTarget(for hunter: Entity) -> UInt32? {
        var bestUntargeted: (UInt32, Float)?
        var bestSteal: (UInt32, Float)?

        let claimed = Set(state.entities.compactMap { e -> UInt32? in
            guard e.kind == .carT, e.isAlive, e.id != hunter.id else { return nil }
            return e.targetID
        })

        for b in state.entities where b.kind == .bCell && b.isAlive {
            let dist = simd_distance(hunter.position, b.position)
            if !claimed.contains(b.id) {
                if bestUntargeted == nil || dist < bestUntargeted!.1 {
                    bestUntargeted = (b.id, dist)
                }
            } else if let other = state.entities.first(where: {
                $0.kind == .carT && $0.isAlive && $0.targetID == b.id && $0.id != hunter.id
            }) {
                let otherDist = simd_distance(other.position, b.position)
                if dist < otherDist * 0.5 {
                    if bestSteal == nil || dist < bestSteal!.1 {
                        bestSteal = (b.id, dist)
                    }
                }
            }
        }

        if let pick = bestUntargeted?.0 { return pick }
        if let steal = bestSteal?.0 {
            // Release previous hunter
            if let oi = state.entities.firstIndex(where: {
                $0.kind == .carT && $0.isAlive && $0.targetID == steal && $0.id != hunter.id
            }) {
                state.entities[oi].targetID = nil
            }
            return steal
        }
        return nil
    }

    private func repopulateBCells(dt: Float) {
        let living = state.entities.filter { $0.kind == .bCell && $0.isAlive }.count
        guard living < 150 else { return }
        // Homeostatic pressure: fewer B-cells → faster spawn (prototype feel, frame-rate independent).
        let pressure = 1 - Double(living) / 100
        let rate = (0.05 + pressure * 0.12) * 60 // prototype was per-frame at ~60fps
        let chance = rate * Double(dt)
        if Double.random(in: 0...1, using: &rng) < chance {
            spawnEdgeBCell()
        }
        // Soft lose: if burden explodes with no CAR-T pressure and mRNA exhausted.
        if living >= 148, state.mRNA < state.currentDose,
           state.entities.filter({ $0.kind == .carT && $0.isAlive }).isEmpty,
           state.entities.filter({ $0.kind == .lnp && $0.isAlive }).isEmpty,
           conversionQueue.isEmpty {
            state.phase = .lost
            state.banner = "B-cell burden rebounded"
        }
    }

    private func spawnEdgeBCell() {
        let w = state.worldSize
        let edge = Int.random(in: 0...3, using: &rng)
        let pos: SIMD2<Float>
        switch edge {
        case 0: pos = SIMD2(40, Float.random(in: 40...(w.y - 40), using: &rng))
        case 1: pos = SIMD2(w.x - 40, Float.random(in: 40...(w.y - 40), using: &rng))
        case 2: pos = SIMD2(Float.random(in: 40...(w.x - 40), using: &rng), 40)
        default: pos = SIMD2(Float.random(in: 40...(w.x - 40), using: &rng), w.y - 40)
        }
        state.entities.append(
            Entity(
                id: nextID(),
                kind: .bCell,
                position: pos,
                velocity: SIMD2(
                    Float.random(in: -20...20, using: &rng),
                    Float.random(in: -20...20, using: &rng)
                ),
                radius: 10,
                life: 100
            )
        )
        spawnSparks(at: pos, colorHint: .bCell)
    }

    private func regenerateMRNA(dt: Double) {
        if state.mRNA < state.maxMRNA {
            state.mRNA = min(state.maxMRNA, state.mRNA + 30 * dt) // ~0.5/frame @60fps
        }
    }

    private func updateTMCC() {
        let b = Double(state.entities.filter { $0.kind == .bCell && $0.isAlive }.count)
        state.tmccLevel = min(1.5, max(0, b / 100))
    }

    private func updatePhases() {
        let b = state.entities.filter { $0.kind == .bCell && $0.isAlive }.count
        if state.phase == .depleting, b < 30 {
            state.phase = .finalPush
            state.banner = "Final push"
        } else if state.phase == .depleting, b < 70, state.banner == nil {
            state.banner = "Depletion underway"
        }
    }

    private func decayCombo() {
        if state.combo > 0, state.elapsedSeconds - state.lastKillTime > 2 {
            state.combo = 0
        }
    }

    private func pruneSparks() {
        state.entities.removeAll { !$0.isAlive && $0.kind != .bCell }
        // Keep dead filter soft — remove lifeless
        state.entities.removeAll { !$0.isAlive }
    }

    private func evaluateEndConditions() {
        let b = state.entities.filter { $0.kind == .bCell && $0.isAlive }.count
        let carts = state.entities.filter { $0.kind == .carT && $0.isAlive }.count
        let lnps = state.entities.filter { $0.kind == .lnp && $0.isAlive }.count
        if b == 0, carts == 0, lnps == 0, conversionQueue.isEmpty {
            state.phase = .won
            state.banner = "Complete B-cell clearance"
        }
    }

    private func refreshCounts() {
        state.bCellCount = state.entities.filter { $0.kind == .bCell && $0.isAlive }.count
        state.carTCount = state.entities.filter { $0.kind == .carT && $0.isAlive && $0.killCount < $0.maxKills }.count
        state.lnpCount = state.entities.filter { $0.kind == .lnp && $0.isAlive }.count
    }

    private func drift(_ e: inout Entity, dt: Float, speedScale: Float) {
        e.position += e.velocity * dt * speedScale
        // Mild wander
        e.velocity += SIMD2(
            Float.random(in: -8...8, using: &rng),
            Float.random(in: -8...8, using: &rng)
        ) * dt
        let speed = simd_length(e.velocity)
        let maxSpeed: Float = e.kind == .lnp ? 55 : 35
        if speed > maxSpeed {
            e.velocity = (e.velocity / speed) * maxSpeed
        }
    }

    private func bounce(_ e: inout Entity, world: SIMD2<Float>) {
        let r = e.radius
        if e.position.x < r { e.position.x = r; e.velocity.x = abs(e.velocity.x) }
        if e.position.x > world.x - r { e.position.x = world.x - r; e.velocity.x = -abs(e.velocity.x) }
        if e.position.y < r { e.position.y = r; e.velocity.y = abs(e.velocity.y) }
        if e.position.y > world.y - r { e.position.y = world.y - r; e.velocity.y = -abs(e.velocity.y) }
    }

    private func clamp(_ p: SIMD2<Float>) -> SIMD2<Float> {
        SIMD2(
            min(max(p.x, 20), state.worldSize.x - 20),
            min(max(p.y, 20), state.worldSize.y - 20)
        )
    }

    private func spawnSparks(at position: SIMD2<Float>, colorHint: EntityKind) {
        let n = Int.random(in: 4...8, using: &rng)
        for _ in 0..<n {
            let angle = Float.random(in: 0...(2 * .pi), using: &rng)
            let speed = Float.random(in: 40...140, using: &rng)
            state.entities.append(
                Entity(
                    id: nextID(),
                    kind: .spark,
                    position: position,
                    velocity: SIMD2(cos(angle), sin(angle)) * speed,
                    radius: colorHint == .carT ? 4 : 3.5,
                    life: Float.random(in: 18...32, using: &rng)
                )
            )
        }
    }

    private func color(for entity: Entity) -> SIMD3<Float> {
        switch entity.kind {
        case .lnp:
            return SIMD3(0.15, 0.95, 0.55)
        case .carT:
            return SIMD3(0.25, 0.85, 1.0)
        case .bCell:
            // Fresh edge spawns flash magenta briefly via age
            if entity.age < 0.45 {
                return SIMD3(1.0, 0.2, 0.95)
            }
            return SIMD3(0.95, 0.18, 0.32)
        case .spark:
            return SIMD3(1.0, 0.85, 0.45)
        }
    }
}
