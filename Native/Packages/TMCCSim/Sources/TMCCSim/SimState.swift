import Foundation
import simd

/// CPU-side simulation snapshot — campaign levels, dose types, timed pulses, evolving pressure.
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
    /// Machine-readable lose reason for UI (`time` / `rebound` / nil).
    public var loseReason: String?

    // Campaign (8 worlds × 4 levels)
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

    // Timed deploy pulse (hit while active for bonus / avoid penalty)
    public var pulseActive: Bool
    public var pulseTimeRemaining: Double
    public var pulseWindowDuration: Double
    public var pulsePeriod: Double
    public var nextPulseAt: Double
    public var pulsesHit: Int
    public var pulsesMissed: Int

    // Rapidly evolving pressure
    public var surgeActive: Bool
    public var surgeTimeRemaining: Double
    public var nextSurgeAt: Double
    public var pressureMeter: Double
    public var tmccWave: Double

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
        pulseActive: Bool = false,
        pulseTimeRemaining: Double = 0,
        pulseWindowDuration: Double = 3.5,
        pulsePeriod: Double = 8,
        nextPulseAt: Double = 4,
        pulsesHit: Int = 0,
        pulsesMissed: Int = 0,
        surgeActive: Bool = false,
        surgeTimeRemaining: Double = 0,
        nextSurgeAt: Double = 20,
        pressureMeter: Double = 0,
        tmccWave: Double = 0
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
        self.pulseActive = pulseActive
        self.pulseTimeRemaining = pulseTimeRemaining
        self.pulseWindowDuration = pulseWindowDuration
        self.pulsePeriod = pulsePeriod
        self.nextPulseAt = nextPulseAt
        self.pulsesHit = pulsesHit
        self.pulsesMissed = pulsesMissed
        self.surgeActive = surgeActive
        self.surgeTimeRemaining = surgeTimeRemaining
        self.nextSurgeAt = nextSurgeAt
        self.pressureMeter = pressureMeter
        self.tmccWave = tmccWave
    }

    public var effectiveDoseCost: Double {
        currentDose * doseType.costMultiplier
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
