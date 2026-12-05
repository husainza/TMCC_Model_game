import Foundation

/// CPU-side simulation snapshot. Rules will grow toward HTML mechanics parity
/// (dose → LNP → CAR-T hunt → TMCC → B-cell repopulation → win/lose).
public struct SimState: Sendable, Equatable {
    public var phase: GamePhase
    public var mRNA: Double
    public var currentDose: Double
    public var carTCount: Int
    public var bCellCount: Int
    public var lnpCount: Int
    public var tmccLevel: Double
    public var score: Int
    public var elapsedSeconds: Double

    public init(
        phase: GamePhase = .loading,
        mRNA: Double = 500,
        currentDose: Double = 20,
        carTCount: Int = 0,
        bCellCount: Int = 100,
        lnpCount: Int = 0,
        tmccLevel: Double = 1,
        score: Int = 0,
        elapsedSeconds: Double = 0
    ) {
        self.phase = phase
        self.mRNA = mRNA
        self.currentDose = currentDose
        self.carTCount = carTCount
        self.bCellCount = bCellCount
        self.lnpCount = lnpCount
        self.tmccLevel = tmccLevel
        self.score = score
        self.elapsedSeconds = elapsedSeconds
    }
}

/// Target-mediated clearance band used by HUD / feedback (ported concept from prototype).
public enum TMCCBand: String, Sendable {
    case low
    case medium
    case high

    public static func band(for level: Double) -> TMCCBand {
        if level > 0.7 { return .high }
        if level > 0.3 { return .medium }
        return .low
    }
}
