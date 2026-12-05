import Foundation
import simd

/// CPU-side simulation snapshot — dose → LNP → CAR-T hunt → TMCC → B-cell repopulation → win/lose.
public struct SimState: Sendable, Equatable {
    public var phase: GamePhase
    public var mRNA: Double
    public var maxMRNA: Double
    public var currentDose: Double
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

    public init(
        phase: GamePhase = .loading,
        mRNA: Double = 700,
        maxMRNA: Double = 700,
        currentDose: Double = 20,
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
        banner: String? = nil
    ) {
        self.phase = phase
        self.mRNA = mRNA
        self.maxMRNA = maxMRNA
        self.currentDose = currentDose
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
