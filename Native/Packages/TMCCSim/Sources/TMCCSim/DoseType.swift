import Foundation

/// In-vivo LNP chassis the player chooses before dosing.
public enum DoseType: String, Sendable, CaseIterable, Equatable {
    case standardLNP
    case efficientLNP
    case targetedLNP
    case stealthLNP

    public var title: String {
        switch self {
        case .standardLNP: return "Standard LNP"
        case .efficientLNP: return "Efficient LNP"
        case .targetedLNP: return "Targeted LNP"
        case .stealthLNP: return "Stealth LNP"
        }
    }

    public var shortTitle: String {
        switch self {
        case .standardLNP: return "LNP"
        case .efficientLNP: return "Eff"
        case .targetedLNP: return "T-LNP"
        case .stealthLNP: return "Stealth"
        }
    }

    /// mRNA cost multiplier vs the dose slider amount.
    public var costMultiplier: Double {
        switch self {
        case .standardLNP: return 1.0
        case .efficientLNP: return 1.2
        case .targetedLNP: return 1.45
        case .stealthLNP: return 1.15
        }
    }

    public var convertDelay: Double {
        switch self {
        case .standardLNP: return 0.85
        case .efficientLNP: return 0.75
        case .targetedLNP: return 0.55
        case .stealthLNP: return 0.95
        }
    }

    /// Extra hunters per mRNA spend.
    public var deliveryEfficiency: Double {
        switch self {
        case .standardLNP: return 1.0
        case .efficientLNP: return 1.25
        case .targetedLNP: return 1.05
        case .stealthLNP: return 0.95
        }
    }

    public var tmccOnCART: Double {
        switch self {
        case .stealthLNP: return 0.80
        default: return 1.0
        }
    }

    public var isClusterSeeking: Bool {
        self == .targetedLNP
    }

    public var hint: String {
        switch self {
        case .standardLNP:
            return "Broad deploy. Reliable expression."
        case .efficientLNP:
            return "+25% hunters per mRNA. Slightly faster convert."
        case .targetedLNP:
            return "Seeks densest B-cell cluster. Costs more."
        case .stealthLNP:
            return "Lower TMCC on those CAR-T. Slower peak."
        }
    }
}
