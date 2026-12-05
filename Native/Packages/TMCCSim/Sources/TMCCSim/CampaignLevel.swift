import Foundation

/// Mario Run–style map: 8 worlds × 4 levels = 32 stages, easy → hard.
public struct CampaignWorld: Sendable, Equatable, Identifiable {
    public var id: Int { index }
    public let index: Int
    public let name: String
    public let theme: String

    public static let worlds: [CampaignWorld] = [
        .init(index: 0, name: "World 1 — Quiet Marrow", theme: "Gentle training ground"),
        .init(index: 1, name: "World 2 — Rising Tide", theme: "Repopulation wakes"),
        .init(index: 2, name: "World 3 — Target Range", theme: "Targeted LNPs unlock"),
        .init(index: 3, name: "World 4 — Clearance Coast", theme: "TMCC waves roll in"),
        .init(index: 4, name: "World 5 — Surge Canyon", theme: "Surges hit hard"),
        .init(index: 5, name: "World 6 — Pulse Rapids", theme: "Tight deploy windows"),
        .init(index: 6, name: "World 7 — Burden Peak", theme: "Homeostasis on overdrive"),
        .init(index: 7, name: "World 8 — Final Protocol", theme: "Everything evolves fast")
    ]
}

public struct CampaignLevel: Sendable, Equatable, Identifiable {
    public var id: Int { index }
    /// Global 0…31 index.
    public let index: Int
    public let worldIndex: Int
    public let levelInWorld: Int
    public let name: String
    public let blurb: String
    public let startingBCells: Int
    public let startingMRNA: Double
    public let maxMRNA: Double
    public let repopMultiplier: Double
    public let tmccMultiplier: Double
    public let timeLimit: Double
    public let pulsePeriod: Double
    public let pulseDuration: Double
    public let surgePeriod: Double
    public let availableDoses: [DoseType]
    public let unlockTargetedAtStart: Bool

    public var world: CampaignWorld { CampaignWorld.worlds[worldIndex] }
    public var stageLabel: String { "W\(worldIndex + 1)-\(levelInWorld + 1)" }
    public var isWorldBoss: Bool { levelInWorld == 3 }
    public var isFinal: Bool { index >= CampaignLevel.totalLevels - 1 }

    public static let levelsPerWorld = 4
    public static let worldCount = 8
    public static var totalLevels: Int { worldCount * levelsPerWorld }

    public static let campaign: [CampaignLevel] = (0..<totalLevels).map { make(index: $0) }

    public static func level(at index: Int) -> CampaignLevel {
        let clamped = min(max(0, index), totalLevels - 1)
        return campaign[clamped]
    }

    public static func make(index: Int) -> CampaignLevel {
        let w = index / levelsPerWorld
        let l = index % levelsPerWorld
        let world = CampaignWorld.worlds[w]
        let progress = Double(index) / Double(max(1, totalLevels - 1)) // 0…1
        let within = Double(l) / 3.0 // 0…1 inside world

        // Difficulty curves — Mario-like: each world steps up; stage 4 is a boss spike.
        // Late worlds ease slightly so W7–W8 stay tense but completable (adversarial pass 4).
        let boss: Double = l == 3 ? 1.15 : 1.0
        let startingBCells = Int((36 + progress * 85 + within * 10) * boss)
        let startingMRNA = min(700, 500 + progress * 160 + (l == 0 ? 40 : 0))
        let maxMRNA = min(700, 600 + progress * 100)
        let repop = (0.30 + progress * 1.05 + within * 0.14) * boss
        let tmcc = (0.38 + progress * 0.95 + within * 0.12) * boss
        let timeLimit = max(85, 130 - progress * 38 - within * 6 - (l == 3 ? 4 : 0))
        let pulsePeriod = max(4.2, 8.2 - progress * 3.2 - within * 0.5)
        let pulseDuration = max(1.45, 3.6 - progress * 1.7 - within * 0.28)
        let surgePeriod = max(12, 42 - progress * 24 - within * 3.5)

        let targetedUnlocked = w >= 2 // World 3 onward
        let doses: [DoseType] = targetedUnlocked ? [.standardLNP, .targetedLNP] : [.standardLNP]

        let stageNames = [
            ["Warm-up", "First Spark", "Steady Hands", "Marrow Gate"],
            ["Ripple", "Undertow", "Crest", "Tide Boss"],
            ["Lock-On", "Cluster Hunt", "Precision", "Range Boss"],
            ["Trough", "Swell", "Breakwater", "Coast Boss"],
            ["Echo", "Cliffside", "Aftershock", "Canyon Boss"],
            ["Metronome", "Staccato", "Dash Pulse", "Rapids Boss"],
            ["Ascent", "Thin Air", "Overburden", "Peak Boss"],
            ["Protocol A", "Protocol B", "Protocol C", "Final Gate"]
        ]

        let blurbs = [
            "Learn deploy pulses. Slow TMCC. Standard LNP only.",
            "Repopulation rises. Keep pressure without panic.",
            "Targeted LNPs unlocked — aim at dense B-cell pockets.",
            "TMCC waves crest and fall. Dose in the troughs.",
            "Surges hit hard. Survive the canyon floods.",
            "Pulse windows shrink. Timing is everything.",
            "Homeostasis screams. Missed pulses punish hard.",
            "Final protocol. Mix dose types under a tight clock."
        ]

        let name = "\(world.name.components(separatedBy: " — ").first ?? "World \(w + 1)") · \(stageNames[w][l])"
        var blurb = blurbs[w]
        if l == 3 { blurb = "Boss stage — " + blurb }

        return CampaignLevel(
            index: index,
            worldIndex: w,
            levelInWorld: l,
            name: name,
            blurb: blurb,
            startingBCells: min(120, startingBCells),
            startingMRNA: startingMRNA,
            maxMRNA: maxMRNA,
            repopMultiplier: repop,
            tmccMultiplier: tmcc,
            timeLimit: timeLimit,
            pulsePeriod: pulsePeriod,
            pulseDuration: pulseDuration,
            surgePeriod: surgePeriod,
            availableDoses: doses,
            unlockTargetedAtStart: targetedUnlocked
        )
    }

    public init(
        index: Int,
        worldIndex: Int,
        levelInWorld: Int,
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
        self.worldIndex = worldIndex
        self.levelInWorld = levelInWorld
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
}
