import Foundation

/// Mario Run–style map: Tier A 8×4 + Tier B 4×4 = 48 stages.
public struct CampaignWorld: Sendable, Equatable, Identifiable {
    public var id: Int { index }
    public let index: Int
    public let name: String
    public let theme: String
    public let tier: Int

    public static let worlds: [CampaignWorld] = [
        .init(index: 0, name: "World 1 — Quiet Marrow", theme: "Window + dose cap", tier: 0),
        .init(index: 1, name: "World 2 — Rising Tide", theme: "CRS Warm + Steroid", tier: 0),
        .init(index: 2, name: "World 3 — Target Range", theme: "Ex vivo + Modified", tier: 0),
        .init(index: 3, name: "World 4 — Clearance Coast", theme: "LN + Ferocious + swap", tier: 0),
        .init(index: 4, name: "World 5 — Surge Canyon", theme: "Stealth + Circular", tier: 0),
        .init(index: 5, name: "World 6 — Pulse Rapids", theme: "Timing + Bridge Vial", tier: 0),
        .init(index: 6, name: "World 7 — Burden Peak", theme: "LN wisdom exam", tier: 0),
        .init(index: 7, name: "World 8 — Final Protocol", theme: "Full roster exam", tier: 0),
        .init(index: 8, name: "World 9 — Window Narrows", theme: "Micro-dosing Perfects", tier: 1),
        .init(index: 9, name: "World 10 — Storm Ward", theme: "CRS ambient bleed", tier: 1),
        .init(index: 10, name: "World 11 — Dual Protocol", theme: "Forced path mastery", tier: 1),
        .init(index: 11, name: "World 12 — Final Exposure", theme: "Lowest caps + echo", tier: 1)
    ]

    public static var tierACount: Int { 8 }
    public static var tierBCount: Int { 4 }
}

public struct CampaignLevel: Sendable, Equatable, Identifiable {
    public var id: Int { index }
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
    public let doseCap: Double
    public let forcedTissue: TissueCompartment?
    public let forcedPath: TherapyPath?
    public let availablePaths: [TherapyPath]
    public let availablePotencies: [CARPotency]
    public let availableCargos: [mRNACargo]
    public let availableTissues: [TissueCompartment]
    public let midRunSwapAllowed: Bool
    public let powerUpRoster: [PowerUpID]
    public let crsAmbient: Double

    public var world: CampaignWorld { CampaignWorld.worlds[worldIndex] }
    public var stageLabel: String { "W\(worldIndex + 1)-\(levelInWorld + 1)" }
    public var isWorldBoss: Bool { levelInWorld == 3 }
    public var isFinal: Bool { index >= CampaignLevel.totalLevels - 1 }
    public var tier: Int { world.tier }
    public var isTierB: Bool { tier >= 1 }

    public static let levelsPerWorld = 4
    public static var worldCount: Int { CampaignWorld.worlds.count }
    public static var tierALevels: Int { CampaignWorld.tierACount * levelsPerWorld }
    public static var totalLevels: Int { worldCount * levelsPerWorld }

    public static let campaign: [CampaignLevel] = (0..<totalLevels).map { make(index: $0) }

    public static func level(at index: Int) -> CampaignLevel {
        let clamped = min(max(0, index), totalLevels - 1)
        return campaign[clamped]
    }

    /// Depth hub opt-in after W6 boss (index 23 cleared → unlock at 24).
    public static let earlyTierBUnlockAfterIndex = 23

    public static func make(index: Int) -> CampaignLevel {
        let w = index / levelsPerWorld
        let l = index % levelsPerWorld
        let world = CampaignWorld.worlds[w]
        let tier = world.tier
        let progress = Double(index) / Double(max(1, totalLevels - 1))
        let within = Double(l) / 3.0
        let boss: Double = l == 3 ? 1.15 : 1.0

        // Approachable early curve: fewer B-cells / slower repop in W1–W2, ramps into LN/Tier B.
        let startingBCells = Int((22 + progress * 78 + within * 8) * boss)
        let startingMRNA = min(700, 520 + progress * 150 + (l == 0 ? 50 : 0))
        let maxMRNA = min(700, 620 + progress * 90)
        var repop = (0.14 + progress * 0.78 + within * 0.10) * boss
        var tmcc = (0.28 + progress * 0.85 + within * 0.10) * boss
        let timeLimit = max(95, 150 - progress * 40 - within * 5 - (l == 3 ? 4 : 0))
        let pulsePeriod = max(4.0, 8.5 - progress * 3.2 - within * 0.45)
        let pulseDuration = max(1.55, 3.9 - progress * 1.7 - within * 0.25)
        let surgePeriod = max(14, 48 - progress * 26 - within * 3.0)

        // Dose caps: Blood high → LN tighter → bosses tighter → Tier B brutal
        var doseCap = 480.0 - progress * 160 - within * 18
        if l == 3 { doseCap -= 30 }
        if tier >= 1 { doseCap *= 0.82 }
        switch w {
        case 0: doseCap = max(doseCap, 460) // W1 generous
        case 1: doseCap = max(doseCap, 420)
        case 2: doseCap = min(max(doseCap, 360), 400)
        case 4: doseCap = min(doseCap, 340)
        case 7: doseCap = min(doseCap, 290)
        case 8: doseCap = min(doseCap, 260)
        case 9: doseCap = min(doseCap, 270)
        case 10: doseCap = min(doseCap, 255)
        case 11: doseCap = min(doseCap, 230)
        default: break
        }
        doseCap = max(200, doseCap)
        if w == 0 { repop *= 0.55; tmcc *= 0.75 } // Quiet Marrow — teach window/cap
        if w == 1 { repop *= 0.78 }

        // Unlocks by world
        var doses: [DoseType] = [.standardLNP]
        if w >= 1 || (w == 1 && l >= 2) { /* Efficient W2-3 */ }
        if w >= 1 { doses.append(.efficientLNP) }
        if w == 1, l < 2 { doses = [.standardLNP] }
        if w >= 2 { doses = [.standardLNP, .efficientLNP, .targetedLNP] }
        if w >= 4 { doses.append(.stealthLNP) }
        // W1 only standard
        if w == 0 { doses = [.standardLNP] }
        if w == 1, l < 2 { doses = [.standardLNP] }
        if w == 1, l >= 2 { doses = [.standardLNP, .efficientLNP] }

        var paths: [TherapyPath] = [.inVivo]
        if w >= 2 { paths.append(.exVivo) }

        var potencies: [CARPotency] = [.steady]
        if w >= 1 { potencies.append(.sharp) } // W2-2
        if w == 1, l < 1 { potencies = [.steady] }
        if w >= 3 { potencies.append(.ferocious) }

        var cargos: [mRNACargo] = [.linear]
        if w >= 2 { cargos.append(.modified) } // W3-2
        if w == 2, l < 1 { cargos = [.linear] }
        if w >= 4 { cargos.append(.circular) } // W5-2
        if w == 4, l < 1 { cargos = [.linear, .modified] }

        var tissues: [TissueCompartment] = [.blood]
        if w >= 1 { tissues.append(.spleen) }
        if w >= 3 { tissues.append(.lymphNodes) }

        var forcedTissue: TissueCompartment? = nil
        var forcedPath: TherapyPath? = nil
        var crsAmbient = 0.0

        switch w {
        case 0:
            forcedTissue = .blood
            forcedPath = .inVivo
        case 1:
            if l >= 1 { forcedTissue = .spleen }
        case 3:
            if l >= 1 { forcedTissue = .lymphNodes }
            tissues = [.lymphNodes, .spleen, .blood]
        case 6:
            forcedTissue = .lymphNodes
            tissues = [.lymphNodes]
        case 8: // Window Narrows
            doseCap = min(doseCap, 230 - Double(l) * 10)
            crsAmbient = 0.5
        case 9: // Storm Ward
            crsAmbient = 3.5 + Double(l)
        case 10: // Dual Protocol — alternate forced paths
            forcedPath = (l % 2 == 0) ? .inVivo : .exVivo
            paths = [forcedPath!]
        case 11: // Final Exposure
            forcedTissue = .lymphNodes
            tissues = [.lymphNodes]
            doseCap = min(doseCap, 210)
            cargos = [.circular, .modified, .linear]
        default:
            break
        }

        // Tissue-driven difficulty blends
        let tissueHint = forcedTissue ?? (tissues.contains(.lymphNodes) && w >= 3 ? .lymphNodes
                                          : tissues.contains(.spleen) && w >= 1 ? .spleen : .blood)
        repop *= tissueHint.repopMult
        tmcc *= tissueHint.tmccMult

        var roster: [PowerUpID] = [.mrnaSiphon]
        if w >= 0 { roster.append(.pulseStretch) }
        if w >= 1 { roster.append(.tmccShade); roster.append(.steroidPremed) }
        if w >= 2 { roster.append(.overexpress); roster.append(.focusBeacon) }
        if w >= 3 { roster.append(.ivFluids) }
        if w >= 4 { roster.append(.clutchChrono) }
        if w >= 5 { roster.append(.bridgeVial) }

        let stageNames: [[String]] = [
            ["Warm-up", "First Spark", "Steady Hands", "Marrow Gate"],
            ["Ripple", "Undertow", "Crest", "Tide Boss"],
            ["Lock-On", "Cluster Hunt", "Precision", "Range Boss"],
            ["Trough", "Swell", "Breakwater", "Coast Boss"],
            ["Echo", "Cliffside", "Aftershock", "Canyon Boss"],
            ["Metronome", "Staccato", "Dash Pulse", "Rapids Boss"],
            ["Ascent", "Thin Air", "Overburden", "Peak Boss"],
            ["Protocol A", "Protocol B", "Protocol C", "Final Gate"],
            ["Needle", "Microdose", "Bright Band", "Narrow Boss"],
            ["Ward", "Bleed", "Premed Route", "Storm Boss"],
            ["In Vivo Exam", "Ex Vivo Exam", "Bridge", "Dual Boss"],
            ["Echo Hold", "Cap Cruel", "Literacy", "Exposure Gate"]
        ]

        let blurbs = [
            "Stay in the bright band. Each level gives only so much dose.",
            "CRS Warm rises if you overcook. Grab Steroid Premed.",
            "Two ways to field CAR-T — in vivo drip or ex vivo bolus.",
            "Lymph nodes harden. Mid-run cargo/chassis swap once.",
            "Stealth chassis and Circular cargo — long echo, respect the window.",
            "Timing exams. Bridge Vial hybrids for clutch clears.",
            "LN-heavy. Ferocious vs Stealth/Circular wisdom.",
            "Mixed tissues. Full roster exam.",
            "Tiny In-band. Micro-dosing Perfects only.",
            "CRS ambient bleed. Route steroids and Coolant.",
            "Forced path per stage. Prove both protocols.",
            "Lowest caps + LN + Circular echo. Full literacy."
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
            startingBCells: min(130, startingBCells),
            startingMRNA: startingMRNA,
            maxMRNA: maxMRNA,
            repopMultiplier: repop,
            tmccMultiplier: tmcc,
            timeLimit: timeLimit,
            pulsePeriod: pulsePeriod,
            pulseDuration: pulseDuration,
            surgePeriod: surgePeriod,
            availableDoses: doses,
            unlockTargetedAtStart: doses.contains(.targetedLNP),
            doseCap: doseCap,
            forcedTissue: forcedTissue,
            forcedPath: forcedPath,
            availablePaths: paths,
            availablePotencies: potencies,
            availableCargos: cargos,
            availableTissues: tissues,
            midRunSwapAllowed: w >= 3,
            powerUpRoster: roster,
            crsAmbient: crsAmbient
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
        unlockTargetedAtStart: Bool,
        doseCap: Double = 420,
        forcedTissue: TissueCompartment? = nil,
        forcedPath: TherapyPath? = nil,
        availablePaths: [TherapyPath] = [.inVivo],
        availablePotencies: [CARPotency] = [.steady],
        availableCargos: [mRNACargo] = [.linear],
        availableTissues: [TissueCompartment] = [.blood],
        midRunSwapAllowed: Bool = false,
        powerUpRoster: [PowerUpID] = [.mrnaSiphon],
        crsAmbient: Double = 0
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
        self.doseCap = doseCap
        self.forcedTissue = forcedTissue
        self.forcedPath = forcedPath
        self.availablePaths = availablePaths
        self.availablePotencies = availablePotencies
        self.availableCargos = availableCargos
        self.availableTissues = availableTissues
        self.midRunSwapAllowed = midRunSwapAllowed
        self.powerUpRoster = powerUpRoster
        self.crsAmbient = crsAmbient
    }
}
