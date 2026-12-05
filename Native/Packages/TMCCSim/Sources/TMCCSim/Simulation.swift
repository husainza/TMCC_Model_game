import Foundation
import simd

/// Campaign battle sim: linear levels, timed pulses, surges, standard + targeted LNP.
public final class Simulation: @unchecked Sendable {
    public private(set) var state: SimState
    private var conversionQueue: [(dueAt: Double, ids: [UInt32], targeted: Bool)] = []
    private var rng = SystemRandomNumberGenerator()
    private var levelConfig = CampaignLevel.level(at: 0)
    /// Cached once per `step` so targeted LNPs don't recompute O(n²) each.
    private var cachedDenseCluster: SIMD2<Float>?
    /// Claimed B-cell targets for CAR-T hunt, rebuilt once per entity pass.
    private var claimedTargets: Set<UInt32> = []
    private var entityIndexByID: [UInt32: Int] = [:]
    private var reduceMotion = false
    private var surgesEnabled = true
    private var boardingMode = false

    public func setReduceMotion(_ enabled: Bool) {
        reduceMotion = enabled
    }

    /// Soft sandbox for interactive boarding — generous mRNA, forced pulse, no surges.
    public func beginBoardingSandbox() {
        boardingMode = true
        surgesEnabled = false
        loadLevel(CampaignLevel.level(at: 0))
        state.mRNA = state.maxMRNA
        state.timeRemaining = 180
        state.timeLimit = 180
        state.nextSurgeAt = 10_000
        state.pressureMeter = 0
        state.loseReason = nil
        // Trim B-cells for a readable teach field
        let keep = min(18, state.entities.filter { $0.kind == .bCell }.count)
        var bSeen = 0
        state.entities.removeAll { e in
            guard e.kind == .bCell else { return false }
            bSeen += 1
            return bSeen > keep
        }
        refreshCounts()
        forcePulseNow(duration: 5)
    }

    public func endBoardingSandbox(resumeLevel index: Int) {
        boardingMode = false
        surgesEnabled = true
        reset(toLevel: index)
    }

    public func forcePulseNow(duration: Double = 4) {
        state.pulseActive = true
        state.pulseTimeRemaining = duration
        state.pulseWindowDuration = duration
        state.nextPulseAt = state.elapsedSeconds + duration + levelConfig.pulsePeriod
        state.banner = nil
    }

    public init(levelIndex: Int = 0) {
        self.state = SimState()
        loadLevel(CampaignLevel.level(at: levelIndex))
    }

    public init(state: SimState) {
        self.state = state
        self.levelConfig = CampaignLevel.level(at: state.levelIndex)
        if self.state.entities.isEmpty {
            seedBCells(count: levelConfig.startingBCells)
            refreshCounts()
        }
    }

    public func step(dt: Double) {
        guard !state.isPaused else { return }
        guard state.phase != .won, state.phase != .lost else { return }

        let clamped = min(0.05, max(0, dt))
        state.elapsedSeconds += clamped
        state.timeRemaining = max(0, state.timeRemaining - clamped)
        state.shake = max(0, state.shake - Float(clamped) * 4)

        if state.phase == .loading, state.elapsedSeconds > 0.35 {
            state.phase = .depleting
            state.banner = state.levelBlurb
        }

        cachedDenseCluster = nil
        updatePulse(dt: clamped)
        updateSurge(dt: clamped)
        convertPendingLNPs()
        updateEntities(dt: Float(clamped))
        repopulateBCells(dt: Float(clamped))
        regenerateMRNA(dt: clamped)
        updateTMCC()
        updatePhases()
        decayCombo()
        pruneDead()
        refreshCounts()
        evaluateEndConditions()

        if state.elapsedSeconds > 3.2, state.banner == state.levelBlurb {
            state.banner = nil
        }
    }

    @discardableResult
    public func deploy() -> Bool {
        guard !state.isPaused else { return false }
        guard state.phase != .won, state.phase != .lost else { return false }
        guard state.availableDoses.contains(state.doseType) else { return false }

        let fullCost = state.effectiveDoseCost
        var doseUsed = state.currentDose
        var cost = fullCost

        // During a deploy pulse, if mRNA is short, still fire a reduced dose so
        // timing skill isn't punished by resource starvation.
        if state.mRNA < cost {
            guard state.pulseActive, state.mRNA >= 10 else { return false }
            let affordRatio = state.mRNA / max(1, cost)
            doseUsed = max(10, state.currentDose * affordRatio)
            cost = state.mRNA
        }
        state.mRNA -= cost

        let count = min(80, max(1, Int(doseUsed / 10)))
        var ids: [UInt32] = []
        ids.reserveCapacity(count)

        let targeted = state.doseType == .targetedLNP
        let anchor = targeted ? densestBCellCluster() : (state.worldSize * 0.5)
        let spread: Float = targeted ? 55 : 85

        for _ in 0..<count {
            let offset = SIMD2<Float>(
                Float.random(in: -spread...spread, using: &rng),
                Float.random(in: -spread * 0.75...spread * 0.75, using: &rng)
            )
            let pos = clamp(anchor + offset)
            let vel = SIMD2<Float>(
                Float.random(in: -40...40, using: &rng),
                Float.random(in: -40...40, using: &rng)
            )
            let id = nextID()
            state.entities.append(
                Entity(
                    id: id,
                    kind: .lnp,
                    position: pos,
                    velocity: vel,
                    radius: targeted ? 8 : 7,
                    life: targeted ? 110 : 100,
                    isTargeted: targeted
                )
            )
            ids.append(id)
        }

        let convertDelay = targeted ? 0.55 : 0.85
        conversionQueue.append((dueAt: state.elapsedSeconds + convertDelay, ids: ids, targeted: targeted))

        if state.pulseActive {
            state.pulsesHit += 1
            state.score += 250
            state.pressureMeter = max(0, state.pressureMeter - 0.18)
            state.banner = doseUsed < state.currentDose
                ? "Pulse (partial dose)"
                : (targeted ? "Pulse + Targeted LNP!" : "Pulse deploy!")
            state.pulseActive = false
            state.pulseTimeRemaining = 0
            state.nextPulseAt = state.elapsedSeconds + levelConfig.pulsePeriod
        } else {
            state.banner = targeted ? "Targeted LNP deployed" : "LNP deployed"
            state.pressureMeter = min(1, state.pressureMeter + 0.04)
        }

        state.shake = min(1.2, state.shake + (targeted ? 0.45 : 0.3))
        refreshCounts()
        return true
    }

    public func setDose(_ dose: Double) {
        state.currentDose = min(700, max(10, dose))
    }

    public func setDoseType(_ type: DoseType) {
        guard state.availableDoses.contains(type) else { return }
        state.doseType = type
        state.banner = type.hint
    }

    public func cycleDoseType() {
        let doses = state.availableDoses
        guard doses.count > 1, let idx = doses.firstIndex(of: state.doseType) else { return }
        setDoseType(doses[(idx + 1) % doses.count])
    }

    public func togglePause() {
        guard state.phase != .won, state.phase != .lost else { return }
        state.isPaused.toggle()
        state.banner = state.isPaused ? "Paused" : nil
    }

    public func reset(toLevel index: Int? = nil) {
        let idx = index ?? state.levelIndex
        conversionQueue.removeAll()
        loadLevel(CampaignLevel.level(at: idx))
    }

    public func advanceOrRestart() {
        if state.phase == .won, !levelConfig.isFinal {
            loadLevel(CampaignLevel.level(at: state.levelIndex + 1))
        } else {
            loadLevel(levelConfig)
        }
    }

    public func renderSnapshot() -> RenderSnapshot {
        var sprites: [RenderSprite] = []
        sprites.reserveCapacity(state.entities.count + 64)
        var links: [HuntLink] = []
        var idIndex: [UInt32: Int] = [:]
        idIndex.reserveCapacity(state.entities.count)
        for (i, e) in state.entities.enumerated() where e.isAlive {
            idIndex[e.id] = i
        }

        for entity in state.entities where entity.isAlive {
            let tint = color(for: entity)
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
                    color: SIMD4(tint.x, tint.y, tint.z, entity.alpha),
                    kind: Float(entity.kind.rawValue),
                    energy: energy
                )
            )
            if entity.kind == .carT, let tid = entity.targetID,
               let ti = idIndex[tid], state.entities[ti].isAlive {
                let target = state.entities[ti]
                let link = HuntLink(from: entity.position, to: target.position)
                links.append(link)
                // Draw hunt beam as faint cyan dots (Metal has no line pipeline yet).
                let delta = link.to - link.from
                let dist = simd_length(delta)
                let steps = max(2, min(7, Int(dist / 36)))
                for s in 1..<steps {
                    let t = Float(s) / Float(steps)
                    sprites.append(
                        RenderSprite(
                            position: link.from + delta * t,
                            radius: 2.4,
                            color: SIMD4(0.35, 0.95, 1.0, 0.28 * entity.alpha),
                            kind: Float(EntityKind.spark.rawValue),
                            energy: 0.9
                        )
                    )
                }
            }
        }

        var tmccVisual = Float(state.tmccLevel)
        if state.surgeActive { tmccVisual = min(1.5, tmccVisual + 0.25) }
        if state.pulseActive { tmccVisual = max(0, tmccVisual - 0.15) }

        return RenderSnapshot(
            sprites: sprites,
            links: links,
            tmccLevel: tmccVisual,
            shake: reduceMotion ? 0 : state.shake,
            worldSize: state.worldSize
        )
    }

    // MARK: - Level load

    private func loadLevel(_ level: CampaignLevel) {
        levelConfig = level
        state = SimState(
            mRNA: level.startingMRNA,
            maxMRNA: level.maxMRNA,
            currentDose: level.index == 0 ? 25 : 40,
            doseType: .standardLNP,
            levelIndex: level.index,
            worldIndex: level.worldIndex,
            levelInWorld: level.levelInWorld,
            stageLabel: level.stageLabel,
            levelName: level.name,
            levelBlurb: level.blurb,
            worldName: level.world.name,
            timeLimit: level.timeLimit,
            timeRemaining: level.timeLimit,
            availableDoses: level.availableDoses,
            isWorldBoss: level.isWorldBoss,
            pulseWindowDuration: level.pulseDuration,
            pulsePeriod: level.pulsePeriod,
            nextPulseAt: 3.5,
            nextSurgeAt: level.surgePeriod * 0.65
        )
        conversionQueue.removeAll()
        cachedDenseCluster = nil
        seedBCells(count: level.startingBCells)
        refreshCounts()
        if level.levelInWorld == 0 {
            state.banner = "\(level.world.name)"
        } else if level.isWorldBoss {
            state.banner = "Boss · \(level.stageLabel)"
        } else {
            state.banner = level.stageLabel
        }
        updateTMCC()
    }

    // MARK: - Timed / evolving systems

    private func updatePulse(dt: Double) {
        if state.pulseActive {
            state.pulseTimeRemaining -= dt
            if state.pulseTimeRemaining <= 0 {
                state.pulseActive = false
                state.pulsesMissed += 1
                state.pressureMeter = min(1, state.pressureMeter + 0.22)
                state.banner = "Missed deploy pulse"
                state.nextPulseAt = state.elapsedSeconds + levelConfig.pulsePeriod * 0.85
            }
            return
        }
        if state.elapsedSeconds >= state.nextPulseAt {
            state.pulseActive = true
            state.pulseTimeRemaining = levelConfig.pulseDuration
            state.pulseWindowDuration = levelConfig.pulseDuration
            state.banner = "DEPLOY PULSE — tap now"
        }
    }

    private func updateSurge(dt: Double) {
        guard surgesEnabled else { return }
        if state.surgeActive {
            state.surgeTimeRemaining -= dt
            if state.surgeTimeRemaining <= 0 {
                state.surgeActive = false
                state.banner = "Surge ended"
                state.nextSurgeAt = state.elapsedSeconds + levelConfig.surgePeriod
            }
            return
        }
        if state.elapsedSeconds >= state.nextSurgeAt {
            state.surgeActive = true
            state.surgeTimeRemaining = 3.5 + Double(levelConfig.index) * 0.4
            state.pressureMeter = min(1, state.pressureMeter + 0.2)
            state.banner = "B-cell surge!"
            state.shake = min(1.6, state.shake + 0.4)
            // Burst spawn — hard cap so late worlds stay playable
            let burst = min(8, 3 + levelConfig.index / 4)
            for _ in 0..<burst { spawnEdgeBCell() }
        }
        // Soft continuous pressure creep (recoverable via kills / pulse hits)
        state.pressureMeter = min(1, state.pressureMeter + dt * (0.004 + Double(levelConfig.index) * 0.0015))
        state.tmccWave = 0.5 + 0.5 * sin(state.elapsedSeconds * (0.35 + Double(levelConfig.index) * 0.08))
    }

    // MARK: - Deploy helpers

    private func densestBCellCluster() -> SIMD2<Float> {
        if let cached = cachedDenseCluster { return cached }
        let cells = state.entities.filter { $0.kind == .bCell && $0.isAlive }
        guard !cells.isEmpty else {
            cachedDenseCluster = state.worldSize * 0.5
            return cachedDenseCluster!
        }
        // Sample candidates to keep O(k·n) instead of full O(n²) on huge boards.
        let stride = max(1, cells.count / 24)
        var best = cells[0].position
        var bestScore: Float = -1
        var i = 0
        while i < cells.count {
            let candidate = cells[i]
            var score: Float = 0
            for other in cells {
                let d = simd_distance(candidate.position, other.position)
                if d < 120 { score += 1 / max(12, d) }
            }
            if score > bestScore {
                bestScore = score
                best = candidate.position
            }
            i += stride
        }
        cachedDenseCluster = best
        return best
    }

    // MARK: - Internals (core loop)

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
            state.entities.append(
                Entity(
                    id: nextID(),
                    kind: .bCell,
                    position: pos,
                    velocity: SIMD2(
                        Float.random(in: -18...18, using: &rng),
                        Float.random(in: -18...18, using: &rng)
                    ),
                    radius: 10,
                    life: 100
                )
            )
        }
    }

    private func convertPendingLNPs() {
        guard !conversionQueue.isEmpty else { return }
        var remaining: [(dueAt: Double, ids: [UInt32], targeted: Bool)] = []
        for item in conversionQueue {
            if state.elapsedSeconds >= item.dueAt {
                var converted = 0
                for id in item.ids {
                    guard let idx = state.entities.firstIndex(where: { $0.id == id && $0.kind == .lnp && $0.isAlive }) else {
                        continue
                    }
                    let pos = state.entities[idx].position
                    let targeted = state.entities[idx].isTargeted
                    state.entities[idx].life = 0
                    state.entities.append(
                        Entity(
                            id: nextID(),
                            kind: .carT,
                            position: pos,
                            velocity: SIMD2(
                                Float.random(in: -30...30, using: &rng),
                                Float.random(in: -30...30, using: &rng)
                            ),
                            radius: targeted ? 15 : 14,
                            life: targeted ? 170 : 150,
                            maxKills: targeted ? 4 : 3,
                            isTargeted: targeted
                        )
                    )
                    converted += 1
                }
                if converted > 0 {
                    state.banner = item.targeted ? "Targeted CAR-T online" : "CAR-T expressed"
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

        // Rebuild indices once per frame for O(1) lookups during hunt.
        entityIndexByID.removeAll(keepingCapacity: true)
        claimedTargets.removeAll(keepingCapacity: true)
        for (i, e) in state.entities.enumerated() where e.isAlive {
            entityIndexByID[e.id] = i
            if e.kind == .carT, let tid = e.targetID {
                claimedTargets.insert(tid)
            }
        }

        for i in state.entities.indices {
            guard state.entities[i].isAlive else { continue }
            state.entities[i].age += dt

            switch state.entities[i].kind {
            case .lnp:
                if state.entities[i].isTargeted {
                    let goal = densestBCellCluster()
                    let delta = goal - state.entities[i].position
                    let dist = simd_length(delta)
                    if dist > 8 {
                        state.entities[i].position += (delta / dist) * 95 * dt
                    }
                } else {
                    drift(&state.entities[i], dt: dt, speedScale: 1)
                }
                bounce(&state.entities[i], world: w)
                state.entities[i].life -= 12 * dt

            case .bCell:
                drift(&state.entities[i], dt: dt, speedScale: state.surgeActive ? 1.2 : 0.7)
                bounce(&state.entities[i], world: w)

            case .carT:
                hunt(index: i, dt: dt)
                bounce(&state.entities[i], world: w)
                let surgeBoost: Float = state.surgeActive ? 1.35 : 1
                state.entities[i].life -= (tmcc * 24 + 3) * dt * surgeBoost

            case .spark:
                state.entities[i].position += state.entities[i].velocity * dt
                state.entities[i].life -= 90 * dt
            }
        }

        for i in state.entities.indices where state.entities[i].kind == .carT && !state.entities[i].isAlive {
            if let tid = state.entities[i].targetID {
                claimedTargets.remove(tid)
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
           let ti = entityIndexByID[tid],
           state.entities[ti].isAlive {
            let target = state.entities[ti]
            let delta = target.position - hunter.position
            let dist = simd_length(delta)
            let speed: Float = hunter.isTargeted ? 190 : 160
            if dist > 4 {
                hunter.position += (delta / max(dist, 0.001)) * speed * dt
            }
            if dist < hunter.radius + target.radius {
                state.entities[ti].life = 0
                claimedTargets.remove(tid)
                spawnSparks(at: target.position, colorHint: .bCell)
                hunter.killCount += 1
                state.totalKills += 1
                state.combo += 1
                state.lastKillTime = state.elapsedSeconds
                state.score += 100 * (1 + Double(state.combo) * 0.1)
                state.pressureMeter = max(0, state.pressureMeter - 0.045)
                state.shake = min(1.8, state.shake + 0.2)
                if hunter.killCount >= hunter.maxKills {
                    hunter.life = 0
                    spawnSparks(at: hunter.position, colorHint: .carT)
                } else {
                    claimedTargets.remove(tid)
                    hunter.targetID = nil
                }
            }
        } else {
            drift(&hunter, dt: dt, speedScale: 1.2)
        }
        state.entities[index] = hunter
    }

    private func isValidTarget(_ id: UInt32?) -> Bool {
        guard let id, let ti = entityIndexByID[id] else { return false }
        let e = state.entities[ti]
        return e.kind == .bCell && e.isAlive
    }

    private func findTarget(for hunter: Entity) -> UInt32? {
        var bestUntargeted: (UInt32, Float)?
        var bestSteal: (UInt32, Float)?

        for b in state.entities where b.kind == .bCell && b.isAlive {
            let dist = simd_distance(hunter.position, b.position)
            if !claimedTargets.contains(b.id) {
                if bestUntargeted == nil || dist < bestUntargeted!.1 {
                    bestUntargeted = (b.id, dist)
                }
            } else if bestSteal == nil || dist < bestSteal!.1 {
                // Cheap steal check: only consider if clearly closer than typical claim range.
                if dist < 90 {
                    bestSteal = (b.id, dist)
                }
            }
        }
        if let pick = bestUntargeted?.0 {
            claimedTargets.insert(pick)
            return pick
        }
        if let steal = bestSteal?.0 {
            // Release previous claim holder if still pointing here.
            for i in state.entities.indices where state.entities[i].kind == .carT
                && state.entities[i].isAlive
                && state.entities[i].id != hunter.id
                && state.entities[i].targetID == steal {
                state.entities[i].targetID = nil
            }
            claimedTargets.insert(steal)
            return steal
        }
        return nil
    }

    private func repopulateBCells(dt: Float) {
        let living = state.entities.filter { $0.kind == .bCell && $0.isAlive }.count
        // Once the board is cleared, do not respawn — let win evaluate.
        guard living > 0 else { return }
        let cap = min(130, 55 + levelConfig.index * 2)
        guard living < cap else { return }

        let pressure = 1 - Double(living) / Double(max(40, levelConfig.startingBCells))
        var rate = (0.04 + pressure * 0.10) * 60 * levelConfig.repopMultiplier
        rate *= 1 + state.pressureMeter * 0.55
        if state.surgeActive { rate *= 1.9 }
        if Double.random(in: 0...1, using: &rng) < rate * Double(dt) {
            spawnEdgeBCell()
        }

        if living >= cap - 2,
           state.mRNA < state.effectiveDoseCost,
           state.entities.filter({ $0.kind == .carT && $0.isAlive }).isEmpty,
           state.entities.filter({ $0.kind == .lnp && $0.isAlive }).isEmpty,
           conversionQueue.isEmpty {
            state.phase = .lost
            state.loseReason = "rebound"
            state.banner = "Burden rebounded — level failed"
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
            // Slightly faster regen on later stages so pulse windows stay actionable.
            let lateBoost = 1.0 + Double(levelConfig.index) * 0.012
            let regen = 30 * dt * lateBoost * (state.pulseActive ? 1.35 : 1)
            state.mRNA = min(state.maxMRNA, state.mRNA + regen)
        }
    }

    private func updateTMCC() {
        let b = Double(state.entities.filter { $0.kind == .bCell && $0.isAlive }.count)
        var level = (b / 110) * levelConfig.tmccMultiplier
        level += state.pressureMeter * 0.28
        level += state.tmccWave * 0.10 * Double(min(levelConfig.index, 20) + 1) / 8
        if state.surgeActive { level += 0.2 }
        state.tmccLevel = min(1.6, max(0, level))
    }

    private func updatePhases() {
        let b = state.entities.filter { $0.kind == .bCell && $0.isAlive }.count
        if state.phase == .depleting, b < max(15, levelConfig.startingBCells / 4) {
            state.phase = .finalPush
            state.banner = "Final push"
        }
    }

    private func decayCombo() {
        if state.combo > 0, state.elapsedSeconds - state.lastKillTime > 2 {
            state.combo = 0
        }
    }

    private func pruneDead() {
        state.entities.removeAll { !$0.isAlive }
        let sparkCap = sparkBudget
        var sparkCount = 0
        for e in state.entities where e.kind == .spark { sparkCount += 1 }
        if sparkCount > sparkCap {
            var keep = sparkCap
            state.entities.removeAll { e in
                guard e.kind == .spark else { return false }
                if keep > 0 { keep -= 1; return false }
                return true
            }
        }
    }

    /// Particle quality tier (0=low, 1=med, 2=high).
    public private(set) var qualityTier: Int = 2
    private var sparkBudget: Int { [16, 32, 48][min(2, max(0, qualityTier))] }

    public func setQualityTier(_ tier: Int) {
        qualityTier = min(2, max(0, tier))
    }

    private func evaluateEndConditions() {
        if state.timeRemaining <= 0 {
            let b = state.entities.filter { $0.kind == .bCell && $0.isAlive }.count
            if b == 0 {
                state.phase = .won
                state.loseReason = nil
                state.banner = clearBanner()
            } else {
                state.phase = .lost
                state.loseReason = "time"
                state.banner = "Time expired"
            }
            return
        }

        // Clear when B-cells are gone — don't force waiting for CAR-T/LNP to expire.
        let b = state.entities.filter { $0.kind == .bCell && $0.isAlive }.count
        if b == 0 {
            state.phase = .won
            state.loseReason = nil
            let bonus = Int(state.timeRemaining * 10) + state.pulsesHit * 100
            state.score += Double(bonus)
            state.banner = clearBanner()
        }
    }

    private func clearBanner() -> String {
        if levelConfig.isFinal { return "All 8 worlds cleared!" }
        if levelConfig.isWorldBoss { return "World \(levelConfig.worldIndex + 1) cleared — next world" }
        return "\(levelConfig.stageLabel) cleared — next"
    }

    private func refreshCounts() {
        state.bCellCount = state.entities.filter { $0.kind == .bCell && $0.isAlive }.count
        state.carTCount = state.entities.filter { $0.kind == .carT && $0.isAlive && $0.killCount < $0.maxKills }.count
        state.lnpCount = state.entities.filter { $0.kind == .lnp && $0.isAlive }.count
    }

    private func drift(_ e: inout Entity, dt: Float, speedScale: Float) {
        e.position += e.velocity * dt * speedScale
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
        let existing = state.entities.lazy.filter { $0.kind == .spark }.count
        guard existing < sparkBudget else { return }
        let n = min(Int.random(in: 3...6, using: &rng), sparkBudget - existing)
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
        // Distinct game orbs (not biological cell shading).
        switch entity.kind {
        case .lnp:
            // Green LNP · Orange targeted LNP
            return entity.isTargeted ? SIMD3(1.0, 0.62, 0.12) : SIMD3(0.18, 0.95, 0.52)
        case .carT:
            // Cyan / sky CAR-T (targeted slightly brighter)
            return entity.isTargeted ? SIMD3(0.45, 0.95, 1.0) : SIMD3(0.25, 0.78, 1.0)
        case .bCell:
            // Hot red B-cells
            return SIMD3(0.98, 0.18, 0.32)
        case .spark:
            return SIMD3(1.0, 0.92, 0.55)
        }
    }
}
