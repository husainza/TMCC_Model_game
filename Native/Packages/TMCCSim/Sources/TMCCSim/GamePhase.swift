import Foundation

/// High-level battle progression mirrors the HTML prototype's loading → depletion → final flow.
public enum GamePhase: String, Sendable, Equatable {
    case loading
    case depleting
    case finalPush
    case won
    case lost
}
