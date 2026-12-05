import Foundation

/// Deploy payload types the player chooses before dosing.
public enum DoseType: String, Sendable, CaseIterable, Equatable {
    case standardLNP
    case targetedLNP

    public var title: String {
        switch self {
        case .standardLNP: return "LNP"
        case .targetedLNP: return "Targeted LNP"
        }
    }

    public var shortTitle: String {
        switch self {
        case .standardLNP: return "LNP"
        case .targetedLNP: return "T-LNP"
        }
    }

    /// mRNA cost multiplier vs the dose slider amount.
    public var costMultiplier: Double {
        switch self {
        case .standardLNP: return 1.0
        case .targetedLNP: return 1.45
        }
    }

    public var hint: String {
        switch self {
        case .standardLNP:
            return "Broad deploy near center. Reliable expression."
        case .targetedLNP:
            return "Seeks densest B-cell cluster. Faster convert, costs more."
        }
    }
}
