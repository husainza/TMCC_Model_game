import Foundation

/// High-level battle progression: loading → depletion → final → win/lose.
public enum GamePhase: String, Sendable, Equatable {
    case loading
    case depleting
    case finalPush
    case won
    case lost

    public var title: String {
        switch self {
        case .loading: return "Loading Dose"
        case .depleting: return "Depletion"
        case .finalPush: return "Final Push"
        case .won: return "Clearance Achieved"
        case .lost: return "Burden Rebound"
        }
    }
}
