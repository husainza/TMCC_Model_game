import Foundation

/// Linear campaign rung: easy early, punishing later.
public struct CampaignLevel: Sendable, Equatable, Identifiable {
    public var id: Int { index }
    public let index: Int
    public let name: String
    public let blurb: String
    public let startingBCells: Int
    public let startingMRNA: Double
    public let maxMRNA: Double
    public let repopMultiplier: Double
    public let tmccMultiplier: Double
    public let timeLimit: Double
    /// Seconds between timed deploy pulses the player should hit.
    public let pulsePeriod: Double
    public let pulseDuration: Double
    public let surgePeriod: Double
    public let availableDoses: [DoseType]
    public let unlockTargetedAtStart: Bool

    public init(
        index: Int,
        name: String,
        blurb: String,
        startingBCells: Int,
        startingMRNA: Double,
        maxMRNA: Double,
        repopMultiplier: Double,
        tmccMultiplier: Double,
        timeLimit: Double,
        pulsePeriod: Double,
        pulseDuration: Double,
        surgePeriod: Double,
        availableDoses: [DoseType],
        unlockTargetedAtStart: Bool
    ) {
        self.index = index
        self.name = name
        self.blurb = blurb
        self.startingBCells = startingBCells
        self.startingMRNA = startingMRNA
        self.maxMRNA = maxMRNA
        self.repopMultiplier = repopMultiplier
        self.tmccMultiplier = tmccMultiplier
        self.timeLimit = timeLimit
        self.pulsePeriod = pulsePeriod
        self.pulseDuration = pulseDuration
        self.surgePeriod = surgePeriod
        self.availableDoses = availableDoses
        self.unlockTargetedAtStart = unlockTargetedAtStart
    }

    public static let campaign: [CampaignLevel] = [
        CampaignLevel(
            index: 0,
            name: "Tutorial Clearance",
            blurb: "Slow TMCC. Hit the green deploy pulses. Standard LNP only.",
            startingBCells: 40,
            startingMRNA: 500,
            maxMRNA: 600,
            repopMultiplier: 0.35,
            tmccMultiplier: 0.45,
            timeLimit: 120,
            pulsePeriod: 8,
            pulseDuration: 3.5,
            surgePeriod: 40,
            availableDoses: [.standardLNP],
            unlockTargetedAtStart: false
        ),
        CampaignLevel(
            index: 1,
            name: "First Pressure",
            blurb: "Repopulation wakes up. Timed pulses matter more.",
            startingBCells: 70,
            startingMRNA: 550,
            maxMRNA: 650,
            repopMultiplier: 0.7,
            tmccMultiplier: 0.7,
            timeLimit: 110,
            pulsePeriod: 7,
            pulseDuration: 2.8,
            surgePeriod: 28,
            availableDoses: [.standardLNP],
            unlockTargetedAtStart: false
        ),
        CampaignLevel(
            index: 2,
            name: "Targeted Unlock",
            blurb: "Targeted LNPs unlocked — steer into dense B-cell pockets.",
            startingBCells: 90,
            startingMRNA: 600,
            maxMRNA: 700,
            repopMultiplier: 0.9,
            tmccMultiplier: 0.9,
            timeLimit: 100,
            pulsePeriod: 6.5,
            pulseDuration: 2.4,
            surgePeriod: 22,
            availableDoses: [.standardLNP, .targetedLNP],
            unlockTargetedAtStart: true
        ),
        CampaignLevel(
            index: 3,
            name: "TMCC Wave",
            blurb: "Clearance spikes in waves. Deploy in the troughs.",
            startingBCells: 110,
            startingMRNA: 620,
            maxMRNA: 700,
            repopMultiplier: 1.1,
            tmccMultiplier: 1.2,
            timeLimit: 95,
            pulsePeriod: 5.5,
            pulseDuration: 2.0,
            surgePeriod: 18,
            availableDoses: [.standardLNP, .targetedLNP],
            unlockTargetedAtStart: true
        ),
        CampaignLevel(
            index: 4,
            name: "Rapid Homeostasis",
            blurb: "Edges flood fast. Missed pulses punish hard.",
            startingBCells: 125,
            startingMRNA: 640,
            maxMRNA: 700,
            repopMultiplier: 1.45,
            tmccMultiplier: 1.35,
            timeLimit: 90,
            pulsePeriod: 5,
            pulseDuration: 1.7,
            surgePeriod: 14,
            availableDoses: [.standardLNP, .targetedLNP],
            unlockTargetedAtStart: true
        ),
        CampaignLevel(
            index: 5,
            name: "Final Protocol",
            blurb: "Everything evolves fast. Mix dose types under the clock.",
            startingBCells: 140,
            startingMRNA: 700,
            maxMRNA: 700,
            repopMultiplier: 1.75,
            tmccMultiplier: 1.55,
            timeLimit: 85,
            pulsePeriod: 4.5,
            pulseDuration: 1.4,
            surgePeriod: 11,
            availableDoses: [.standardLNP, .targetedLNP],
            unlockTargetedAtStart: true
        )
    ]

    public static func level(at index: Int) -> CampaignLevel {
        let clamped = min(max(0, index), campaign.count - 1)
        return campaign[clamped]
    }

    public var isFinal: Bool { index >= CampaignLevel.campaign.count - 1 }
}
