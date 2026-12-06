import Foundation
import simd

/// Campaign battle sim: therapeutic window · CRS · dose cap · dual paths · loadout · power-ups.
public final class Simulation: @unchecked Sendable {
    public private(set) var state: SimState
    private var conversionQueue: [(dueAt: Double, ids: [UInt32], chassis: DoseType)] = []
    private var rng: SeededGenerator
    private var levelConfig = CampaignLevel.level(at: 0)
    private var cachedDenseCluster: SIMD2<Float>?
    private var claimedTargets: Set<UInt32> = []
    private var entityIndexByID: [UInt32: Int] = [:]
    private var reduceMotion = false
    private var surgesEnabled = true
    private var boardingMode = false
    private var nextPowerUpAt: Double = 12
    private var pendingLoadout: PlayerLoadout = .starter

    public private(set) var qualityTier: Int = 2
    private var sparkBudget: Int { [16, 32, 48][min(2, max(0, qualityTier))] }

    public func setReduceMotion(_ enabled: Bool) { reduceMotion = enabled }
    public func setQualityTier(_ tier: Int) { qualityTier = min(2, max(0, tier)) }

    public func beginBoardingSandbox() {
        boardingMode = true
        surgesEnabled = false
        pendingLoadout = .starter
        loadLevel(CampaignLevel.level(at: 0), loadout: .starter)
        state.mRNA = state.maxMRNA
        state.timeRemaining = 180
        state.timeLimit = 180
        state.nextSurgeAt = 10_000
        state.pressureMeter = 0
        state.loseReason = nil
        state.doseCap = 500
        state.doseSpent = 0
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

    public init(levelIndex: Int = 0, loadout: PlayerLoadout = .starter, seed: UInt64 = 0xC4A1_7E57) {
        self.state = SimState()
        self.pendingLoadout = loadout
        self.rng = SeededGenerator(seed: seed &+ UInt64(levelIndex) &* 0x9E37)
        loadLevel(CampaignLevel.level(at: levelIndex), loadout: loadout)
    }

    public init(state: SimState, seed: UInt64 = 0xC4A1_7E57) {
        self.state = state
        self.pendingLoadout = state.loadout
        self.rng = SeededGenerator(seed: seed)
        self.levelConfig = CampaignLevel.level(at: state.levelIndex)
        if self.state.entities.isEmpty {
            seedBCells(count: levelConfig.startingBCells)
            refreshCounts()
        }
    }

    public func applyLoadout(_ loadout: PlayerLoadout) {
        pendingLoadout = sanitize(loadout, for: levelConfig)
        state.loadout = pendingLoadout
        if pendingLoadout.path == .inVivo {
            state.doseType = pendingLoadout.chassis
        }
    }

    public func midRunSwap(chassis: DoseType? = nil, cargo: mRNACargo? = nil) -> Bool {
        guard state.midRunSwapAvailable, !state.midRunSwapUsed else { return false }
        guard levelConfig.midRunSwapAllowed else { return false }
        if let chassis, state.loadout.path == .inVivo, state.availableDoses.contains(chassis) {
            state.loadout.chassis = chassis
            state.doseType = chassis
            state.midRunSwapUsed = true
            state.banner = "Chassis swap · \(chassis.shortTitle)"
            return true
        }
        if let cargo, levelConfig.availableCargos.contains(cargo) {
            state.loadout.cargo = cargo
            state.midRunSwapUsed = true
            state.banner = "Cargo swap · \(cargo.title)"
            return true
        }
        return false
    }

    public func step(dt: Double) {
        guard !state.isPaused else { return }
        guard state.phase != .won, state.phase != .lost else { return }

        let clamped = min(0.05, max(0, dt))
        let fieldDt = state.fieldSlowRemaining > 0 ? clamped * 0.65 : clamped

        state.elapsedSeconds += clamped
        state.timeRemaining = max(0, state.timeRemaining - clamped)
        state.shake = max(0, state.shake - Float(clamped) * 4)
        if state.fieldSlowRemaining > 0 {
            state.fieldSlowRemaining = max(0, state.fieldSlowRemaining - clamped)
        }

        if state.phase == .loading, state.elapsedSeconds > 0.35 {
            state.phase = .depleting
            state.banner = state.levelBlurb
        }

        cachedDenseCluster = nil
        updatePulse(dt: clamped)
        updateSurge(dt: clamped)
        updateWindowAndCRS(dt: clamped)
        updatePowerUps(dt: clamped)
        convertPendingLNPs()
        updateEntities(dt: Float(fieldDt))
        repopulateBCells(dt: Float(fieldDt))
        regenerateMRNA(dt: clamped)
        updateTMCC()
        updatePhases()
        decayCombo()
        maybeSpawnPowerUp()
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

        if state.deployBlockedByCap {
            state.banner = "Dose cap empty"
            state.shake = min(1.0, state.shake + 0.15)
            return false
        }

        let timing = classifyTiming()
        state.lastTiming = timing

        if state.loadout.path == .exVivo {
            return deployExVivo(timing: timing)
        }
        return deployInVivo(timing: timing)
    }

    public func setDose(_ dose: Double) {
        state.currentDose = min(700, max(10, dose))
    }

    public func setDoseType(_ type: DoseType) {
        guard state.loadout.path == .inVivo else { return }
        guard state.availableDoses.contains(type) else { return }
        state.doseType = type
        state.loadout.chassis = type
        state.banner = type.hint
    }

    public func cycleDoseType() {
        guard state.loadout.path == .inVivo else { return }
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
        loadLevel(CampaignLevel.level(at: idx), loadout: pendingLoadout)
    }

    public func advanceOrRestart() {
        if state.phase == .won, !levelConfig.isFinal {
            loadLevel(CampaignLevel.level(at: state.levelIndex + 1), loadout: pendingLoadout)
        } else {
            loadLevel(levelConfig, loadout: pendingLoadout)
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
            case .bCell:
                let smug: Float = state.windowBand == .under ? 0.15 : 0
                energy = 0.45 + 0.2 * sin(entity.age * 3 + Float(entity.id)) + smug
            case .spark: energy = entity.alpha
            case .powerUp: energy = 0.9 + 0.1 * sin(entity.age * 5)
            }
            sprites.append(
                RenderSprite(
                    position: entity.position,
                    radius: entity.radius * (entity.kind == .spark ? (0.4 + entity.alpha) : 1),
                    color: SIMD4(tint.x, tint.y, tint.z, entity.alpha),
                    kind: Float(entity.kind.rawValue),
                    energy: energy,
                    motif: motif(for: entity)
                )
            )
            if entity.kind == .carT, entity.isExVivo {
                sprites.append(
                    RenderSprite(
                        position: entity.position,
                        radius: entity.radius * 0.32,
                        color: SIMD4(1, 1, 1, 0.92 * entity.alpha),
                        kind: Float(EntityKind.spark.rawValue),
                        energy: 1,
                        motif: 0
                    )
                )
            }
            if entity.kind == .carT, let tid = entity.targetID,
               let ti = idIndex[tid], state.entities[ti].isAlive {
                let target = state.entities[ti]
                let link = HuntLink(from: entity.position, to: target.position)
                links.append(link)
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
                                            energy: 0.9,
                                            motif: 0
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
            worldSize: state.worldSize,
            windowLevel: Float(state.therapeuticWindow),
            crsLevel: Float(state.crsLevel),
            fieldSlow: state.fieldSlowRemaining > 0 ? 0.65 : 1
        )
    }

    // MARK: - Deploy paths

    private func deployInVivo(timing: PulseTiming) -> Bool {
        guard state.availableDoses.contains(state.doseType) else { return false }

        var doseUsed = state.currentDose
        var cost = state.effectiveDoseCost
        if state.overdriveReady {
            cost *= 0.9
            state.overdriveReady = false
        }

        if state.mRNA < cost {
            guard state.pulseActive, state.mRNA >= 10 else { return false }
            let affordRatio = state.mRNA / max(1, cost)
            doseUsed = max(10, state.currentDose * affordRatio)
            cost = state.mRNA
        }

        // Cap spend is exposure units ≈ cost
        let spend = min(cost, state.doseCapRemaining)
        if spend < 5 { return false }
        if spend < cost {
            doseUsed *= spend / cost
            cost = spend
        }

        state.mRNA -= cost
        state.doseSpent += cost

        let efficiency = state.doseType.deliveryEfficiency * timing.deliveryMult
        let count = min(80, max(1, Int((doseUsed / 10) * efficiency)))
        var ids: [UInt32] = []
        ids.reserveCapacity(count)

        let targeted = state.doseType.isClusterSeeking || state.beaconRemaining > 0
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
                    isTargeted: targeted,
                    cargo: state.loadout.cargo,
                    tmccDecayMult: Float(state.loadout.cargo.tmccDecayMult)
                )
            )
            ids.append(id)
        }

        let convertDelay = state.doseType.convertDelay + state.loadout.cargo.expressionDelay
            - state.loadout.potency.convertBonus * 0.2
        conversionQueue.append((dueAt: state.elapsedSeconds + max(0.35, convertDelay), ids: ids, chassis: state.doseType))

        applyDoseConsequences(doseUsed: doseUsed, cost: cost, timing: timing, path: .inVivo)
        refreshCounts()
        return true
    }

    private func deployExVivo(timing: PulseTiming) -> Bool {
        let unitsPer = TherapyPath.exVivoExposurePerCAR
        var requested = max(1, Int(state.currentDose / 10))
        requested = min(40, requested)
        var spend = Double(requested) * unitsPer
        if state.overdriveReady {
            spend *= 0.9
            state.overdriveReady = false
        }
        if spend > state.doseCapRemaining {
            requested = max(1, Int(floor(state.doseCapRemaining / unitsPer)))
            spend = Double(requested) * unitsPer
        }
        guard requested > 1 || state.doseCapRemaining >= unitsPer else {
            state.banner = "Dose cap empty"
            return false
        }

        state.doseSpent += spend
        let delivery = timing.deliveryMult
        let spawn = max(1, Int(Double(requested) * delivery))
        let anchor = state.beaconRemaining > 0 ? densestBCellCluster() : state.worldSize * 0.5
        let spread: Float = 70

        for _ in 0..<spawn {
            let offset = SIMD2<Float>(
                Float.random(in: -spread...spread, using: &rng),
                Float.random(in: -spread * 0.7...spread * 0.7, using: &rng)
            )
            spawnCART(
                at: clamp(anchor + offset),
                targeted: false,
                exVivo: true,
                chassisTMCC: 1.0
            )
        }

        applyDoseConsequences(doseUsed: spend, cost: spend, timing: timing, path: .exVivo)
        refreshCounts()
        return true
    }

    private func applyDoseConsequences(doseUsed: Double, cost: Double, timing: PulseTiming, path: TherapyPath) {
        let capFrac = cost / max(1, state.doseCap)
        let mega = cost >= state.doseCapRemaining * 0.6 + cost * 0.5 // ≥60% of remaining-ish
        let megaAlt = capFrac >= 0.18 || cost >= max(40, state.doseCap * 0.18)

        // Window shove
        var shove = capFrac * state.loadout.potency.windowPeakMult * state.loadout.cargo.peakMult * path.windowShove
        if timing == .perfect { shove *= 0.85 } // seats inside window better
        if timing == .off { shove *= 1.25 } // wastes into Over
        state.therapeuticWindow = min(1.0, state.therapeuticWindow + shove)

        // CRS — queue into pending so the meter fills progressively (not an instant spike).
        var crsGain = 1.6 + shove * 26 * state.loadout.potency.crsGainMult
        crsGain *= timing.crsMult
        crsGain *= state.crsGainMult
        if mega || megaAlt { crsGain *= 1.45 * state.loadout.cargo.crsSpikeOnMega }
        if state.surgeActive, doseUsed >= state.currentDose * 0.5 { crsGain *= 1.15 }
        if state.windowBand == .over { crsGain *= 1.35 }
        if state.crsBand == .warm || state.crsBand == .hot { crsGain *= 1.12 }
        // Off-pulse megas punish harder than Perfect microdoses
        if timing == .off, mega || megaAlt { crsGain *= 1.35 }
        // Early worlds forgive careful play — teach before punish
        if levelConfig.worldIndex == 0, timing == .perfect || timing == .good { crsGain *= 0.4 }
        else if levelConfig.worldIndex == 0 { crsGain *= 0.75 }
        else if levelConfig.worldIndex == 1, timing != .off { crsGain *= 0.7 }
        state.crsPending = min(120, state.crsPending + crsGain)

        if timing == .nearMiss, state.nearMissRefundsLeft > 0, path == .inVivo {
            state.mRNA = min(state.maxMRNA, state.mRNA + 8)
            state.nearMissRefundsLeft -= 1
        }

        if state.pulseActive {
            state.pulsesHit += 1
            state.score += timing == .perfect ? 350 : 250
            state.pressureMeter = max(0, state.pressureMeter - 0.18)
            state.banner = timing == .perfect
                ? "Perfect pulse"
                : (path == .exVivo ? "Ex vivo pulse!" : "Pulse deploy!")
            state.pulseActive = false
            state.pulseTimeRemaining = 0
            state.lastPulseClosedAt = state.elapsedSeconds
            state.nextPulseAt = state.elapsedSeconds + levelConfig.pulsePeriod
        } else {
            state.banner = path == .exVivo ? "Ex vivo CAR-T" : "\(state.doseType.shortTitle) deployed"
            state.pressureMeter = min(1, state.pressureMeter + 0.04)
        }

        state.shake = min(1.2, state.shake + (path == .exVivo ? 0.4 : 0.3))
    }

    private func classifyTiming() -> PulseTiming {
        if state.pulseActive {
            let frac = 1 - state.pulseTimeRemaining / max(0.1, state.pulseWindowDuration)
            if frac <= 0.35 { return .perfect }
            return .good
        }
        if state.elapsedSeconds - state.lastPulseClosedAt <= 0.2 {
            return .nearMiss
        }
        return .off
    }

    // MARK: - Level load

    private func loadLevel(_ level: CampaignLevel, loadout: PlayerLoadout) {
        levelConfig = level
        let kit = sanitize(loadout, for: level)
        pendingLoadout = kit
        nextPowerUpAt = 8 + Double.random(in: 0...6, using: &rng)

        state = SimState(
            mRNA: level.startingMRNA,
            maxMRNA: level.maxMRNA,
            currentDose: level.index == 0 ? 25 : 40,
            doseType: kit.path == .inVivo ? kit.chassis : .standardLNP,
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
            tier: level.tier,
            pulseWindowDuration: level.pulseDuration,
            pulsePeriod: level.pulsePeriod,
            nextPulseAt: 3.5,
            nextSurgeAt: level.surgePeriod * 0.65,
            loadout: kit,
            doseCap: level.doseCap,
            doseSpent: 0,
            therapeuticWindow: 0.28,
            powerUpPickCap: level.isWorldBoss ? 4 : 3,
            midRunSwapAvailable: level.midRunSwapAllowed
        )
        conversionQueue.removeAll()
        cachedDenseCluster = nil
        seedBCells(count: level.startingBCells)
        if level.isWorldBoss {
            seedBossAnchor()
        }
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

    private func sanitize(_ loadout: PlayerLoadout, for level: CampaignLevel) -> PlayerLoadout {
        var kit = loadout
        if let forced = level.forcedPath {
            kit.path = forced
        } else if !level.availablePaths.contains(kit.path) {
            kit.path = level.availablePaths.first ?? .inVivo
        }
        if let forced = level.forcedTissue {
            kit.tissue = forced
        } else if !level.availableTissues.contains(kit.tissue) {
            kit.tissue = level.availableTissues.first ?? .blood
        }
        if !level.availableDoses.contains(kit.chassis) {
            kit.chassis = level.availableDoses.first ?? .standardLNP
        }
        if !level.availablePotencies.contains(kit.potency) {
            kit.potency = level.availablePotencies.first ?? .steady
        }
        if !level.availableCargos.contains(kit.cargo) {
            kit.cargo = level.availableCargos.first ?? .linear
        }
        // W1-1 forced starter
        if level.index == 0 {
            kit = .starter
        }
        return kit
    }

    // MARK: - Window / CRS

    private func updateWindowAndCRS(dt: Double) {
        let halfLife = state.loadout.tissue.windowHalfLife
        let decay = pow(0.5, dt / max(0.1, halfLife))
        var effectiveDecay = decay
        if state.windowBand == .over {
            effectiveDecay = pow(0.5, dt / max(0.1, halfLife * (1 + state.loadout.cargo.overLinger * 3)))
        }
        state.therapeuticWindow *= effectiveDecay

        // Drain pending CRS into the visible meter (~8–14 units/sec depending on heat).
        if state.crsPending > 0 {
            let drainRate = 8.0 + state.crsLevel * 0.06
            let drain = min(state.crsPending, drainRate * dt)
            state.crsPending -= drain
            state.crsLevel = min(100, state.crsLevel + drain)
        }

        // Natural CRS cool-down when not Over-window and not flooding pending
        let coolRate: Double
        switch state.windowBand {
        case .under: coolRate = 5.5
        case .inWindow: coolRate = 4.2
        case .over: coolRate = 0.6
        }
        if state.crsPending < 0.5 {
            state.crsLevel = max(0, state.crsLevel - coolRate * dt)
        }
        state.crsLevel = min(100, state.crsLevel + levelConfig.crsAmbient * dt * 0.55)
        state.crsLevel = min(100, state.crsLevel + state.loadout.tissue.crsAmbientBleed * dt * 0.08)

        if state.loadout.cargo == .circular, state.crsBand == .warm || state.crsBand == .hot,
           state.therapeuticWindow > 0.4 {
            state.crsPending = min(80, state.crsPending + 0.55 * dt)
        }

        state.timeTracked += dt
        if state.windowBand == .inWindow {
            state.timeInWindow += dt
            state.underTelegraphSeconds = 0
        } else if state.windowBand == .under {
            if state.bCellCount > 0 {
                let rising = state.bCellCount > levelConfig.startingBCells / 3
                if rising { state.underTelegraphSeconds += dt }
            }
        } else {
            state.underTelegraphSeconds = 0
        }

        if state.crsLevel >= 100 {
            state.phase = .lost
            state.loseReason = "crs"
            state.banner = "FAILED / CRS"
            state.shake = 1.8
        }
    }

    // MARK: - Power-ups

    private func updatePowerUps(dt: Double) {
        if state.powerUpTimeRemaining > 0 {
            state.powerUpTimeRemaining -= dt
            if state.powerUpTimeRemaining <= 0 {
                state.activePowerUp = nil
                state.crsGainMult = 1
                state.shadeTMCCMult = 1
            }
        }
        if state.beaconRemaining > 0 {
            state.beaconRemaining = max(0, state.beaconRemaining - dt)
        }

        // Auto-collect overlapping "player presence" — pickups near center of mass of CAR-T or midfield
        let magnet = state.entities.first(where: { $0.kind == .carT && $0.isAlive })?.position
            ?? state.worldSize * 0.5
        for i in state.entities.indices where state.entities[i].kind == .powerUp && state.entities[i].isAlive {
            let d = simd_distance(state.entities[i].position, magnet)
            if d < 55 || state.entities[i].age > 14 {
                if let id = state.entities[i].powerUp {
                    collectPowerUp(id)
                }
                state.entities[i].life = 0
            } else {
                // Drift toward magnet slowly
                let delta = magnet - state.entities[i].position
                let dist = simd_length(delta)
                if dist > 1 {
                    state.entities[i].position += (delta / dist) * 28 * Float(dt)
                }
            }
        }

        // Steroid pity
        if state.crsLevel >= 70, !state.steroidSpawned, state.powerUpsPicked < state.powerUpPickCap {
            spawnPowerUp(.steroidPremed)
            state.steroidSpawned = true
        }
    }

    private func maybeSpawnPowerUp() {
        guard !boardingMode else { return }
        guard state.powerUpsPicked < state.powerUpPickCap else { return }
        guard state.entities.filter({ $0.kind == .powerUp && $0.isAlive }).isEmpty else { return }
        guard state.elapsedSeconds >= nextPowerUpAt else { return }
        nextPowerUpAt = state.elapsedSeconds + Double.random(in: 10...18, using: &rng)

        var roster = levelConfig.powerUpRoster
        if state.crsLevel >= 40, roster.contains(.steroidPremed) {
            // Bias steroid when CRS elevated
            if Double.random(in: 0...1, using: &rng) < 0.55 {
                spawnPowerUp(.steroidPremed)
                return
            }
        }
        if state.loadout.path == .exVivo {
            roster.removeAll { $0 == .bridgeVial }
        }
        guard let pick = roster.randomElement(using: &rng) else { return }
        spawnPowerUp(pick)
    }

    private func spawnPowerUp(_ id: PowerUpID) {
        guard state.entities.filter({ $0.kind == .powerUp && $0.isAlive }).isEmpty else {
            if state.queuedPowerUp == nil { state.queuedPowerUp = id }
            return
        }
        let pos = SIMD2<Float>(
            Float.random(in: 120...(state.worldSize.x - 120), using: &rng),
            Float.random(in: 100...(state.worldSize.y - 100), using: &rng)
        )
        state.entities.append(
            Entity(
                id: nextID(),
                kind: .powerUp,
                position: pos,
                velocity: .zero,
                radius: 12,
                life: 200,
                powerUp: id
            )
        )
    }

    private func collectPowerUp(_ id: PowerUpID) {
        state.powerUpsPicked += 1
        state.activePowerUp = id
        switch id {
        case .pulseStretch:
            state.pulseStretchNext = true
            state.powerUpTimeRemaining = 0.1
            state.banner = "Wide Pulse armed"
        case .mrnaSiphon:
            state.mRNA = min(state.maxMRNA, state.mRNA + state.maxMRNA * 0.12)
            // Explicitly does NOT raise doseCap
            state.banner = "mRNA Siphon"
            state.powerUpTimeRemaining = 0.5
        case .tmccShade:
            state.shadeTMCCMult = 0.75
            state.powerUpTimeRemaining = 5
            state.banner = "Shade"
        case .overexpress:
            for i in state.entities.indices where state.entities[i].kind == .carT && state.entities[i].isAlive {
                state.entities[i].maxKills += 1
            }
            state.banner = "Overexpress"
            state.powerUpTimeRemaining = 0.5
        case .focusBeacon:
            state.beaconRemaining = 4
            state.banner = "Beacon"
            state.powerUpTimeRemaining = 4
        case .steroidPremed:
            state.crsLevel = max(0, state.crsLevel - 35)
            state.crsPending = max(0, state.crsPending * 0.25)
            state.crsGainMult = 0.4
            state.powerUpTimeRemaining = 4
            state.steroidSpawned = true
            state.banner = "Steroid Premed"
            state.shake = min(1.2, state.shake + 0.2)
        case .ivFluids:
            state.crsLevel = max(0, state.crsLevel - 15)
            state.crsPending = max(0, state.crsPending * 0.5)
            let target = 0.5
            state.therapeuticWindow += (target - state.therapeuticWindow) * 0.45
            state.powerUpTimeRemaining = 1.5
            state.banner = "Coolant Drop"
        case .bridgeVial:
            guard state.loadout.path == .inVivo else { break }
            let spend = min(40, state.doseCapRemaining)
            state.doseSpent += spend
            let n = max(4, Int(spend / 5))
            for _ in 0..<min(8, n) {
                let offset = SIMD2<Float>(Float.random(in: -60...60, using: &rng), Float.random(in: -40...40, using: &rng))
                spawnCART(at: clamp(state.worldSize * 0.5 + offset), targeted: false, exVivo: true, chassisTMCC: 1)
            }
            state.banner = "Bridge Vial"
            state.powerUpTimeRemaining = 0.5
        case .clutchChrono:
            state.fieldSlowRemaining = 2.2
            state.banner = "Chrono"
            state.powerUpTimeRemaining = 2.2
        }
        if let queued = state.queuedPowerUp {
            state.queuedPowerUp = nil
            spawnPowerUp(queued)
        }
        refreshCounts()
    }

    // MARK: - Timed systems

    private func updatePulse(dt: Double) {
        if state.pulseActive {
            state.pulseTimeRemaining -= dt
            if state.pulseTimeRemaining <= 0 {
                state.pulseActive = false
                state.pulsesMissed += 1
                state.lastPulseClosedAt = state.elapsedSeconds
                state.pressureMeter = min(1, state.pressureMeter + 0.22)
                state.banner = "Missed deploy pulse"
                state.nextPulseAt = state.elapsedSeconds + levelConfig.pulsePeriod * 0.85
            }
            return
        }
        if state.elapsedSeconds >= state.nextPulseAt {
            state.pulseActive = true
            var duration = levelConfig.pulseDuration
            if state.pulseStretchNext {
                duration *= 1.4
                state.pulseStretchNext = false
            }
            if state.crsBand == .hot { duration *= 0.85 }
            state.pulseTimeRemaining = duration
            state.pulseWindowDuration = duration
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
            state.surgeTimeRemaining = 3.5 + Double(levelConfig.index) * 0.35
            state.pressureMeter = min(1, state.pressureMeter + 0.2)
            state.banner = "B-cell surge!"
            state.shake = min(1.6, state.shake + 0.4)
            let burst = min(8, 3 + levelConfig.index / 5)
            for _ in 0..<burst { spawnEdgeBCell() }
        }
        state.pressureMeter = min(1, state.pressureMeter + dt * (0.004 + Double(levelConfig.index) * 0.0012))
        state.tmccWave = 0.5 + 0.5 * sin(state.elapsedSeconds * (0.35 + Double(levelConfig.index) * 0.06))
    }

    // MARK: - Internals

    private func densestBCellCluster() -> SIMD2<Float> {
        if let cached = cachedDenseCluster { return cached }
        let cells = state.entities.filter { $0.kind == .bCell && $0.isAlive }
        guard !cells.isEmpty else {
            cachedDenseCluster = state.worldSize * 0.5
            return cachedDenseCluster!
        }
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

    private func seedBossAnchor() {
        let pos = state.worldSize * 0.5
        state.entities.append(
            Entity(
                id: nextID(),
                kind: .bCell,
                position: pos,
                velocity: SIMD2(12, -10),
                radius: 16,
                life: 100,
                isBossAnchor: true
            )
        )
    }

    private func spawnCART(at pos: SIMD2<Float>, targeted: Bool, exVivo: Bool, chassisTMCC: Double) {
        let life: Float = targeted ? 170 : (exVivo ? 160 : 150)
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
                life: life,
                maxKills: state.loadout.potency.maxKills,
                isTargeted: targeted,
                isExVivo: exVivo,
                cargo: state.loadout.cargo,
                tmccDecayMult: Float(state.loadout.cargo.tmccDecayMult * chassisTMCC),
                expressionDelay: Float(state.loadout.cargo.expressionDelay)
            )
        )
    }

    private func convertPendingLNPs() {
        guard !conversionQueue.isEmpty else { return }
        var remaining: [(dueAt: Double, ids: [UInt32], chassis: DoseType)] = []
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
                    spawnCART(
                        at: pos,
                        targeted: targeted,
                        exVivo: false,
                        chassisTMCC: item.chassis.tmccOnCART
                    )
                    converted += 1
                }
                if converted > 0 {
                    state.banner = item.chassis == .targetedLNP ? "Targeted CAR-T online" : "CAR-T expressed"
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

        entityIndexByID.removeAll(keepingCapacity: true)
        claimedTargets.removeAll(keepingCapacity: true)
        for (i, e) in state.entities.enumerated() where e.isAlive {
            entityIndexByID[e.id] = i
            if e.kind == .carT, let tid = e.targetID {
                claimedTargets.insert(tid)
            }
        }

        let crsJitter: Float = state.crsBand == .warm || state.crsBand == .hot ? 18 : 0
        let accuracy: Float = state.crsBand == .warm ? 0.90 : 1.0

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
                if state.entities[i].expressionDelay > 0 {
                    state.entities[i].expressionDelay -= dt
                    drift(&state.entities[i], dt: dt, speedScale: 0.4)
                } else {
                    hunt(index: i, dt: dt, accuracy: accuracy, jitter: crsJitter)
                }
                bounce(&state.entities[i], world: w)
                let surgeBoost: Float = state.surgeActive ? 1.35 : 1
                let lifeDrain: Float = state.crsBand == .hot ? 1.35 : 1
                let cargoTMCC = state.entities[i].tmccDecayMult
                let potencySus = Float(state.loadout.potency.tmccSuscept)
                state.entities[i].life -= (tmcc * 24 * cargoTMCC * potencySus + 3) * dt * surgeBoost * lifeDrain

            case .spark:
                state.entities[i].position += state.entities[i].velocity * dt
                state.entities[i].life -= 90 * dt

            case .powerUp:
                state.entities[i].life -= 2 * dt
                bounce(&state.entities[i], world: w)
            }
        }

        for i in state.entities.indices where state.entities[i].kind == .carT && !state.entities[i].isAlive {
            if let tid = state.entities[i].targetID {
                claimedTargets.remove(tid)
            }
            state.entities[i].targetID = nil
        }
    }

    private func hunt(index: Int, dt: Float, accuracy: Float, jitter: Float) {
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
            var aim = target.position
            if jitter > 0 {
                aim += SIMD2(
                    Float.random(in: -jitter...jitter, using: &rng),
                    Float.random(in: -jitter...jitter, using: &rng)
                )
            }
            let delta = aim - hunter.position
            let dist = simd_length(delta)
            let speed: Float = (hunter.isTargeted ? 190 : 160) * accuracy
            if dist > 4 {
                hunter.position += (delta / max(dist, 0.001)) * speed * dt
            }
            let harden = state.loadout.tissue.harden
            let hitRadius = (hunter.radius + target.radius) * (1 - harden * 0.5)
            if dist < hitRadius {
                // Boss anchor seeds repop instead of dying cleanly first time
                if state.entities[ti].isBossAnchor, state.entities[ti].life > 40 {
                    state.entities[ti].life = 40
                    spawnEdgeBCell()
                    spawnEdgeBCell()
                } else {
                    state.entities[ti].life = 0
                }
                claimedTargets.remove(tid)
                spawnSparks(at: target.position, colorHint: .bCell)
                hunter.killCount += 1
                state.totalKills += 1
                state.combo += 1
                state.lastKillTime = state.elapsedSeconds
                state.comboHeat = min(3, state.comboHeat + 0.35)
                let tissueScore = state.loadout.tissue.scoreMult
                state.score += 100 * (1 + Double(state.combo) * 0.1) * tissueScore
                state.pressureMeter = max(0, state.pressureMeter - 0.045)
                state.shake = min(1.8, state.shake + 0.2)

                // LN multi-kill CRS tick while Hot combo — progressive, not instant
                if state.loadout.tissue == .lymphNodes, state.combo >= 3, state.crsBand == .hot || state.comboHeat > 1.5 {
                    state.crsPending = min(80, state.crsPending + 0.35)
                }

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
        guard living > 0 else { return }
        let cap = min(130, 55 + levelConfig.index * 2)
        guard living < cap else { return }

        let pressure = 1 - Double(living) / Double(max(40, levelConfig.startingBCells))
        // Softer base spawn so early clears are reachable; tissue/world multipliers still bite later.
        var rate = (0.018 + pressure * 0.055) * 60 * levelConfig.repopMultiplier
        rate *= 1 + state.pressureMeter * 0.35
        if state.surgeActive { rate *= 1.55 }
        if state.windowBand == .under { rate *= 1.18 }
        if state.windowBand == .inWindow { rate *= 0.85 }
        if state.carTCount >= 6 { rate *= 0.82 } // hunters suppress repop slightly
        if Double.random(in: 0...1, using: &rng) < rate * Double(dt) {
            spawnEdgeBCell()
        }

        if living >= cap - 2,
           state.deployBlockedByCap || state.mRNA < 10,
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
            let lateBoost = 1.0 + Double(min(levelConfig.index, 24)) * 0.012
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
        level *= state.shadeTMCCMult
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
        if state.combo > 0, state.elapsedSeconds - state.lastKillTime > 1.6 {
            state.combo = 0
            if state.comboHeat >= 2.5 {
                state.overdriveReady = true
            }
            state.comboHeat = max(0, state.comboHeat - 0.8)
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

    private func evaluateEndConditions() {
        if state.phase == .lost { return }

        if state.timeRemaining <= 0 {
            let b = state.entities.filter { $0.kind == .bCell && $0.isAlive }.count
            if b == 0 {
                winStage()
            } else {
                state.phase = .lost
                state.loseReason = "time"
                state.banner = "Time expired"
            }
            return
        }

        let b = state.entities.filter { $0.kind == .bCell && $0.isAlive }.count
        if b == 0 {
            winStage()
        }
    }

    private func winStage() {
        state.phase = .won
        state.loseReason = nil
        let bonus = Int(state.timeRemaining * 10) + state.pulsesHit * 100
        state.score += Double(bonus)
        state.score *= 1 + state.windowScoreBonus
        state.banner = clearBanner()
    }

    private func clearBanner() -> String {
        if levelConfig.isFinal { return "All protocols cleared!" }
        if levelConfig.isWorldBoss {
            if levelConfig.worldIndex == 7 {
                return "Tier A clear — Depth unlocked"
            }
            return "World \(levelConfig.worldIndex + 1) cleared — next world"
        }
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

    private func motif(for entity: Entity) -> Float {
        switch entity.kind {
        case .lnp: return entity.isTargeted ? 1.5 : 1 // hex / pointed hex
        case .bCell: return entity.isBossAnchor ? 2.5 : 2 // spikes
        case .carT: return entity.isExVivo ? 5 : 3 // ring vs chevron
        case .powerUp: return 4 // diamond
        case .spark: return 0
        }
    }

    private func color(for entity: Entity) -> SIMD3<Float> {
        switch entity.kind {
        case .lnp:
            switch true {
            case entity.isTargeted: return SIMD3(1.0, 0.62, 0.12)
            default:
                // Efficient = teal-green, Stealth = muted green
                return SIMD3(0.18, 0.95, 0.52)
            }
        case .carT:
            return entity.isExVivo
                ? SIMD3(0.35, 0.88, 1.0)
                : (entity.isTargeted ? SIMD3(0.45, 0.95, 1.0) : SIMD3(0.25, 0.78, 1.0))
        case .bCell:
            return entity.isBossAnchor ? SIMD3(1.0, 0.35, 0.2) : SIMD3(0.98, 0.18, 0.32)
        case .spark:
            return SIMD3(1.0, 0.92, 0.55)
        case .powerUp:
            switch entity.powerUp {
            case .steroidPremed: return SIMD3(1.0, 0.78, 0.62)
            case .ivFluids: return SIMD3(0.55, 0.9, 0.95)
            case .mrnaSiphon: return SIMD3(0.55, 1.0, 0.35)
            case .tmccShade: return SIMD3(0.35, 0.55, 1.0)
            case .overexpress: return SIMD3(1.0, 0.35, 0.75)
            case .focusBeacon: return SIMD3(1.0, 0.55, 0.15)
            case .pulseStretch: return SIMD3(0.7, 0.4, 1.0)
            case .bridgeVial: return SIMD3(0.85, 0.95, 1.0)
            case .clutchChrono: return SIMD3(0.95, 0.95, 0.95)
            case .none: return SIMD3(0.9, 0.9, 0.5)
            }
        }
    }
}
