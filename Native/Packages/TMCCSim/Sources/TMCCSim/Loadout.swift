import Foundation

/// In vivo LNP→CAR drip vs ready ex vivo CAR-T boluses.
public enum TherapyPath: String, Sendable, CaseIterable, Equatable {
    case inVivo
    case exVivo

    public var title: String {
        switch self {
        case .inVivo: return "In vivo"
        case .exVivo: return "Ex vivo"
        }
    }

    public var hint: String {
        switch self {
        case .inVivo: return "LNP orbs convert into cyan CAR-T."
        case .exVivo: return "Deploy ready CAR-T with a white inner pip."
        }
    }

    /// Extra window shove per deploy (ex vivo hits harder).
    public var windowShove: Double {
        switch self {
        case .inVivo: return 1.0
        case .exVivo: return 1.35
        }
    }

    /// Exposure units spent per ex vivo CAR-T spawned.
    public static let exVivoExposurePerCAR: Double = 12
}

public enum TissueCompartment: String, Sendable, CaseIterable, Equatable {
    case blood
    case spleen
    case lymphNodes

    public var title: String {
        switch self {
        case .blood: return "Blood"
        case .spleen: return "Spleen"
        case .lymphNodes: return "Lymph nodes"
        }
    }

    public var shortTitle: String {
        switch self {
        case .blood: return "Blood"
        case .spleen: return "Spleen"
        case .lymphNodes: return "LN"
        }
    }

    public var windowHalfLife: Double {
        switch self {
        case .blood: return 6
        case .spleen: return 8
        case .lymphNodes: return 10
        }
    }

    public var repopMult: Double {
        switch self {
        case .blood: return 0.85
        case .spleen: return 1.0
        case .lymphNodes: return 1.25
        }
    }

    public var tmccMult: Double {
        switch self {
        case .blood: return 0.9
        case .spleen: return 1.05
        case .lymphNodes: return 1.2
        }
    }

    /// Damage resist on B-cells (fraction of kill radius needed).
    public var harden: Float {
        switch self {
        case .blood: return 0
        case .spleen: return 0.10
        case .lymphNodes: return 0.25
        }
    }

    public var scoreMult: Double {
        switch self {
        case .blood: return 1.0
        case .spleen: return 1.15
        case .lymphNodes: return 1.35
        }
    }

    public var crsAmbientBleed: Double {
        switch self {
        case .blood: return 0
        case .spleen: return 0.4
        case .lymphNodes: return 1.1
        }
    }
}

public enum CARPotency: String, Sendable, CaseIterable, Equatable {
    case steady
    case sharp
    case ferocious

    public var title: String {
        switch self {
        case .steady: return "Steady"
        case .sharp: return "Sharp"
        case .ferocious: return "Ferocious"
        }
    }

    public var maxKills: Int {
        switch self {
        case .steady: return 3
        case .sharp: return 4
        case .ferocious: return 5
        }
    }

    public var convertBonus: Double {
        switch self {
        case .steady: return 0
        case .sharp: return 0.15
        case .ferocious: return 0.25
        }
    }

    public var crsGainMult: Double {
        switch self {
        case .steady: return 1.0
        case .sharp: return 1.10
        case .ferocious: return 1.22
        }
    }

    public var tmccSuscept: Double {
        switch self {
        case .steady: return 1.0
        case .sharp: return 1.10
        case .ferocious: return 1.08
        }
    }

    public var costMult: Double {
        switch self {
        case .steady: return 1.0
        case .sharp: return 1.0
        case .ferocious: return 1.08
        }
    }

    public var windowPeakMult: Double {
        switch self {
        case .steady: return 1.0
        case .sharp: return 1.08
        case .ferocious: return 1.18
        }
    }
}

public enum mRNACargo: String, Sendable, CaseIterable, Equatable {
    case linear
    case modified
    case circular

    public var title: String {
        switch self {
        case .linear: return "Linear"
        case .modified: return "Modified"
        case .circular: return "Circular"
        }
    }

    public var oneLiner: String {
        switch self {
        case .linear: return "Fast spark. Burns out in heat."
        case .modified: return "Holds the line. Don’t overdrive in red heat."
        case .circular: return "Long echo. Respect the window—or the echo cooks you."
        }
    }

    public var tmccDecayMult: Double {
        switch self {
        case .linear: return 1.15
        case .modified: return 0.75
        case .circular: return 0.55
        }
    }

    public var expressionDelay: Double {
        switch self {
        case .linear: return 0
        case .modified: return 0.12
        case .circular: return 0.28
        }
    }

    public var peakMult: Double {
        switch self {
        case .linear: return 1.10
        case .modified: return 1.0
        case .circular: return 0.92
        }
    }

    public var costMult: Double {
        switch self {
        case .linear: return 1.0
        case .modified: return 1.25
        case .circular: return 1.4
        }
    }

    public var crsSpikeOnMega: Double {
        switch self {
        case .linear: return 1.25
        case .modified: return 1.05
        case .circular: return 0.9
        }
    }

    /// Circular holds window Up longer after dosing.
    public var overLinger: Double {
        switch self {
        case .linear: return 0
        case .modified: return 0.05
        case .circular: return 0.18
        }
    }
}

public enum PowerUpID: String, Sendable, CaseIterable, Equatable {
    case pulseStretch
    case mrnaSiphon
    case tmccShade
    case overexpress
    case focusBeacon
    case steroidPremed
    case ivFluids
    case bridgeVial
    case clutchChrono

    public var title: String {
        switch self {
        case .pulseStretch: return "Wide Pulse"
        case .mrnaSiphon: return "mRNA Siphon"
        case .tmccShade: return "Shade"
        case .overexpress: return "Overexpress"
        case .focusBeacon: return "Beacon"
        case .steroidPremed: return "Steroid Premed"
        case .ivFluids: return "Coolant Drop"
        case .bridgeVial: return "Bridge Vial"
        case .clutchChrono: return "Chrono"
        }
    }

    public var pauseLegend: String {
        switch self {
        case .pulseStretch: return "Next pulse lasts longer."
        case .mrnaSiphon: return "Fills mRNA — does not raise the dose cap."
        case .tmccShade: return "Cools TMCC weather briefly."
        case .overexpress: return "Living CAR-T gain one kill charge."
        case .focusBeacon: return "Pulls hunters to the densest cluster."
        case .steroidPremed: return "Cytokine storm relief — cools CRS briefly."
        case .ivFluids: return "Soft CRS drop and window recenter assist."
        case .bridgeVial: return "Spawns a small ready CAR-T squad (in vivo)."
        case .clutchChrono: return "Slows the field — clock stays real-time."
        }
    }
}

public enum WindowBand: String, Sendable, Equatable {
    case under
    case inWindow
    case over

    public static func band(for level: Double) -> WindowBand {
        if level < 0.35 { return .under }
        if level > 0.72 { return .over }
        return .inWindow
    }
}

public enum CRSBand: String, Sendable, Equatable {
    case calm
    case warm
    case hot
    case collapse

    public static func band(for level: Double) -> CRSBand {
        if level >= 86 { return .collapse }
        if level >= 61 { return .hot }
        if level >= 31 { return .warm }
        return .calm
    }
}

public enum PulseTiming: String, Sendable, Equatable {
    case perfect
    case good
    case off
    case nearMiss

    public var deliveryMult: Double {
        switch self {
        case .perfect: return 1.15
        case .good: return 1.05
        case .off: return 0.80
        case .nearMiss: return 0.85
        }
    }

    public var crsMult: Double {
        switch self {
        case .perfect: return 0.75
        case .good: return 0.90
        case .off: return 1.15
        case .nearMiss: return 1.12
        }
    }
}

/// Pre-stage kit the player confirms before combat.
public struct PlayerLoadout: Sendable, Equatable {
    public var path: TherapyPath
    public var tissue: TissueCompartment
    public var chassis: DoseType
    public var potency: CARPotency
    public var cargo: mRNACargo

    public static let starter = PlayerLoadout(
        path: .inVivo,
        tissue: .blood,
        chassis: .standardLNP,
        potency: .steady,
        cargo: .linear
    )

    public init(
        path: TherapyPath = .inVivo,
        tissue: TissueCompartment = .blood,
        chassis: DoseType = .standardLNP,
        potency: CARPotency = .steady,
        cargo: mRNACargo = .linear
    ) {
        self.path = path
        self.tissue = tissue
        self.chassis = chassis
        self.potency = potency
        self.cargo = cargo
    }

    public var costMultiplier: Double {
        let chassisCost = path == .inVivo ? chassis.costMultiplier : 1.0
        return chassisCost * potency.costMult * cargo.costMult
    }
}
