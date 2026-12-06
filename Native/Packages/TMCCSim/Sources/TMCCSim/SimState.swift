import Foundation
import simd

/// CPU-side simulation snapshot — campaign, loadout, window/CRS/cap adrenaline spine.
public struct SimState: Sendable, Equatable {
    public var phase: GamePhase
    public var mRNA: Double
    public var maxMRNA: Double
    public var currentDose: Double
    public var doseType: DoseType
    public var carTCount: Int
    public var bCellCount: Int
    public var lnpCount: Int
    public var tmccLevel: Double
    public var score: Double
    public var combo: Int
    public var totalKills: Int
    public var elapsedSeconds: Double
    public var isPaused: Bool
    public var worldSize: SIMD2<Float>
    public var entities: [Entity]
    public var nextEntityID: UInt32
    public var shake: Float
    public var lastKillTime: Double
    public var banner: String?
    /// Machine-readable lose reason (`time` / `rebound` / `crs` / `tmcc` / nil).
    public var loseReason: String?

    // Campaign
    public var levelIndex: Int
    public var worldIndex: Int
    public var levelInWorld: Int
    public var stageLabel: String
    public var levelName: String
    public var levelBlurb: String
    public var worldName: String
    public var timeLimit: Double
    public var timeRemaining: Double
    public var availableDoses: [DoseType]
    public var isWorldBoss: Bool
    public var tier: Int

    // Timed deploy pulse
    public var pulseActive: Bool
    public var pulseTimeRemaining: Double
    public var pulseWindowDuration: Double
    public var pulsePeriod: Double
    public var nextPulseAt: Double
    public var pulsesHit: Int
    public var pulsesMissed: Int
    public var nearMissRefundsLeft: Int
    public var lastPulseClosedAt: Double

    // Rapidly evolving pressure
    public var surgeActive: Bool
    public var surgeTimeRemaining: Double
    public var nextSurgeAt: Double
    public var pressureMeter: Double
    public var tmccWave: Double

    // Adrenaline spine
    public var loadout: PlayerLoadout
    public var doseCap: Double
    public var doseSpent: Double
    public var therapeuticWindow: Double
    public var crsLevel: Double
    /// Queued CRS that drains into `crsLevel` over time (progressive feel).
    public var crsPending: Double
    public var timeInWindow: Double
    public var timeTracked: Double
    public var underTelegraphSeconds: Double
    public var lastTiming: PulseTiming
    public var comboHeat: Double
    public var overdriveReady: Bool

    // Power-ups / mid-run
    public var activePowerUp: PowerUpID?
    public var powerUpTimeRemaining: Double
    public var queuedPowerUp: PowerUpID?
    public var powerUpsPicked: Int
    public var powerUpPickCap: Int
    public var steroidSpawned: Bool
    public var midRunSwapUsed: Bool
    public var midRunSwapAvailable: Bool
    public var fieldSlowRemaining: Double
    public var crsGainMult: Double
    public var shadeTMCCMult: Double
    public var beaconRemaining: Double
    public var pulseStretchNext: Bool
    public var unlockHints: [String]

    public init(
        phase: GamePhase = .loading,
        mRNA: Double = 500,
        maxMRNA: Double = 700,
        currentDose: Double = 20,
        doseType: DoseType = .standardLNP,
        carTCount: Int = 0,
        bCellCount: Int = 0,
        lnpCount: Int = 0,
        tmccLevel: Double = 1,
        score: Double = 0,
        combo: Int = 0,
        totalKills: Int = 0,
        elapsedSeconds: Double = 0,
        isPaused: Bool = false,
        worldSize: SIMD2<Float> = SIMD2(1000, 600),
        entities: [Entity] = [],
        nextEntityID: UInt32 = 1,
        shake: Float = 0,
        lastKillTime: Double = 0,
        banner: String? = nil,
        loseReason: String? = nil,
        levelIndex: Int = 0,
        worldIndex: Int = 0,
        levelInWorld: Int = 0,
        stageLabel: String = "W1-1",
        levelName: String = "World 1 · Warm-up",
        levelBlurb: String = "",
        worldName: String = "World 1 — Quiet Marrow",
        timeLimit: Double = 120,
        timeRemaining: Double = 120,
        availableDoses: [DoseType] = [.standardLNP],
        isWorldBoss: Bool = false,
        tier: Int = 0,
        pulseActive: Bool = false,
        pulseTimeRemaining: Double = 0,
        pulseWindowDuration: Double = 3.5,
        pulsePeriod: Double = 8,
        nextPulseAt: Double = 4,
        pulsesHit: Int = 0,
        pulsesMissed: Int = 0,
        nearMissRefundsLeft: Int = 2,
        lastPulseClosedAt: Double = -10,
        surgeActive: Bool = false,
        surgeTimeRemaining: Double = 0,
        nextSurgeAt: Double = 20,
        pressureMeter: Double = 0,
        tmccWave: Double = 0,
        loadout: PlayerLoadout = .starter,
        doseCap: Double = 420,
        doseSpent: Double = 0,
        therapeuticWindow: Double = 0.25,
        crsLevel: Double = 0,
        crsPending: Double = 0,
        timeInWindow: Double = 0,
        timeTracked: Double = 0,
        underTelegraphSeconds: Double = 0,
        lastTiming: PulseTiming = .off,
        comboHeat: Double = 0,
        overdriveReady: Bool = false,
        activePowerUp: PowerUpID? = nil,
        powerUpTimeRemaining: Double = 0,
        queuedPowerUp: PowerUpID? = nil,
        powerUpsPicked: Int = 0,
        powerUpPickCap: Int = 3,
        steroidSpawned: Bool = false,
        midRunSwapUsed: Bool = false,
        midRunSwapAvailable: Bool = false,
        fieldSlowRemaining: Double = 0,
        crsGainMult: Double = 1,
        shadeTMCCMult: Double = 1,
        beaconRemaining: Double = 0,
        pulseStretchNext: Bool = false,
        unlockHints: [String] = []
    ) {
        self.phase = phase
        self.mRNA = mRNA
        self.maxMRNA = maxMRNA
        self.currentDose = currentDose
        self.doseType = doseType
        self.carTCount = carTCount
        self.bCellCount = bCellCount
        self.lnpCount = lnpCount
        self.tmccLevel = tmccLevel
        self.score = score
        self.combo = combo
        self.totalKills = totalKills
        self.elapsedSeconds = elapsedSeconds
        self.isPaused = isPaused
        self.worldSize = worldSize
        self.entities = entities
        self.nextEntityID = nextEntityID
        self.shake = shake
        self.lastKillTime = lastKillTime
        self.banner = banner
        self.loseReason = loseReason
        self.levelIndex = levelIndex
        self.worldIndex = worldIndex
        self.levelInWorld = levelInWorld
        self.stageLabel = stageLabel
        self.levelName = levelName
        self.levelBlurb = levelBlurb
        self.worldName = worldName
        self.timeLimit = timeLimit
        self.timeRemaining = timeRemaining
        self.availableDoses = availableDoses
        self.isWorldBoss = isWorldBoss
        self.tier = tier
        self.pulseActive = pulseActive
        self.pulseTimeRemaining = pulseTimeRemaining
        self.pulseWindowDuration = pulseWindowDuration
        self.pulsePeriod = pulsePeriod
        self.nextPulseAt = nextPulseAt
        self.pulsesHit = pulsesHit
        self.pulsesMissed = pulsesMissed
        self.nearMissRefundsLeft = nearMissRefundsLeft
        self.lastPulseClosedAt = lastPulseClosedAt
        self.surgeActive = surgeActive
        self.surgeTimeRemaining = surgeTimeRemaining
        self.nextSurgeAt = nextSurgeAt
        self.pressureMeter = pressureMeter
        self.tmccWave = tmccWave
        self.loadout = loadout
        self.doseCap = doseCap
        self.doseSpent = doseSpent
        self.therapeuticWindow = therapeuticWindow
        self.crsLevel = crsLevel
        self.crsPending = crsPending
        self.timeInWindow = timeInWindow
        self.timeTracked = timeTracked
        self.underTelegraphSeconds = underTelegraphSeconds
        self.lastTiming = lastTiming
        self.comboHeat = comboHeat
        self.overdriveReady = overdriveReady
        self.activePowerUp = activePowerUp
        self.powerUpTimeRemaining = powerUpTimeRemaining
        self.queuedPowerUp = queuedPowerUp
        self.powerUpsPicked = powerUpsPicked
        self.powerUpPickCap = powerUpPickCap
        self.steroidSpawned = steroidSpawned
        self.midRunSwapUsed = midRunSwapUsed
        self.midRunSwapAvailable = midRunSwapAvailable
        self.fieldSlowRemaining = fieldSlowRemaining
        self.crsGainMult = crsGainMult
        self.shadeTMCCMult = shadeTMCCMult
        self.beaconRemaining = beaconRemaining
        self.pulseStretchNext = pulseStretchNext
        self.unlockHints = unlockHints
    }

    public var effectiveDoseCost: Double {
        currentDose * loadout.costMultiplier
    }

    public var doseCapRemaining: Double {
        max(0, doseCap - doseSpent)
    }

    public var doseCapFractionRemaining: Double {
        doseCapRemaining / max(1, doseCap)
    }

    public var deployBlockedByCap: Bool {
        doseSpent >= doseCap - 0.5
    }

    /// Ex vivo vial pips derived from remaining exposure.
    public var vialPips: Int {
        Int(floor(doseCapRemaining / TherapyPath.exVivoExposurePerCAR))
    }

    public var windowBand: WindowBand { WindowBand.band(for: therapeuticWindow) }
    public var crsBand: CRSBand { CRSBand.band(for: crsLevel) }

    public var windowScoreBonus: Double {
        guard timeTracked > 1 else { return 0 }
        let ratio = timeInWindow / timeTracked
        return min(0.20, ratio * 0.20)
    }

    public var debriefLine: String {
        let winPct = timeTracked > 0 ? Int((timeInWindow / timeTracked) * 100) : 0
        let crsName: String
        switch crsBand {
        case .calm: crsName = "Calm"
        case .warm: crsName = "Warm"
        case .hot: crsName = "Hot"
        case .collapse: crsName = "Collapse"
        }
        return "Stayed in window \(winPct)% · CRS peaked \(crsName) · \(loadout.cargo.title) · \(loadout.tissue.shortTitle)"
    }
}

/// Target-mediated clearance band used by HUD / feedback.
public enum TMCCBand: String, Sendable {
    case low
    case medium
    case high

    public static func band(for level: Double) -> TMCCBand {
        if level > 0.7 { return .high }
        if level > 0.3 { return .medium }
        return .low
    }

    public var label: String {
        switch self {
        case .low: return "LOW"
        case .medium: return "MID"
        case .high: return "HIGH"
        }
    }
}
