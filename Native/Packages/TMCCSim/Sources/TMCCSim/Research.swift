import Foundation

extension TherapyPath: Codable {}
extension TissueCompartment: Codable {}
extension mRNACargo: Codable {}

// MARK: - LNP design (Part 2)

public enum IonizableLipid: String, Codable, Sendable, CaseIterable {
    case fastRelease, balanced, slowRelease
    public var title: String { [.fastRelease: "Fast-release", .balanced: "Balanced", .slowRelease: "Slow-release"][self]! }
    public var peakMult: Double { [.fastRelease: 1.18, .balanced: 1.0, .slowRelease: 0.88][self]! }
    public var crsMult: Double { [.fastRelease: 1.2, .balanced: 1.0, .slowRelease: 0.9][self]! }
    public var convertDelay: Double { [.fastRelease: 0.55, .balanced: 0.85, .slowRelease: 1.1][self]! }
}

public enum LigandKind: String, Codable, Sendable, CaseIterable {
    case none, antiCD5, antiCD7
    public var title: String { [.none: "No ligand", .antiCD5: "Anti-CD5", .antiCD7: "Anti-CD7"][self]! }
    public var deliveryBonus: Double { [.none: 0, .antiCD5: 0.16, .antiCD7: 0.22][self]! }
    public var feasibilityCost: Double { [.none: 0, .antiCD5: 6, .antiCD7: 10][self]! }
}

public struct LNPDesign: Codable, Sendable, Equatable {
    public var ionizable: IonizableLipid = .balanced
    public var fusogenicHelper: Bool = false
    public var cholesterolHigh: Bool = false // false=med, true=high (low via stability tradeoff below)
    public var pegPercent: Double = 1.5     // 0.5 / 1.5 / 3.0
    public var sizeNM: Double = 90          // 60 / 90 / 130
    public var positiveCharge: Bool = false
    public var negativeCharge: Bool = false
    public var ligand: LigandKind = .none
    public var ligandHighDensity: Bool = false
    public init() {}
    public init(ionizable: IonizableLipid = .balanced, fusogenicHelper: Bool = false, cholesterolHigh: Bool = false,
                pegPercent: Double = 1.5, sizeNM: Double = 90, positiveCharge: Bool = false, negativeCharge: Bool = false,
                ligand: LigandKind = .none, ligandHighDensity: Bool = false) {
        self.ionizable = ionizable; self.fusogenicHelper = fusogenicHelper; self.cholesterolHigh = cholesterolHigh
        self.pegPercent = pegPercent; self.sizeNM = sizeNM; self.positiveCharge = positiveCharge
        self.negativeCharge = negativeCharge; self.ligand = ligand; self.ligandHighDensity = ligandHighDensity
    }

    /// Derived delivery efficiency (the old chassis efficiency, now computed).
    public var delivery: Double {
        var d = 0.62
        if fusogenicHelper { d += 0.18 }
        if positiveCharge { d += 0.12 } else if negativeCharge { d -= 0.05 }
        d += ligand.deliveryBonus + (ligandHighDensity && ligand != .none ? 0.06 : 0)
        d -= max(0, pegPercent - 1.5) * 0.07   // high PEG blunts uptake
        d -= abs(sizeNM - 90) * 0.0008
        return min(1.25, max(0.25, d))
    }
    public var stability: Double {
        var s = 0.55 + (cholesterolHigh ? 0.22 : 0.08) + pegPercent * 0.05
        if ionizable == .slowRelease { s += 0.08 }
        return min(1.1, s)
    }
    public var tolerability: Double { // higher = gentler
        var t = 0.75 - (positiveCharge ? 0.22 : 0) + (negativeCharge ? 0.08 : 0) + pegPercent * 0.04
        if ionizable == .fastRelease { t -= 0.08 }
        return min(1.05, max(0.2, t))
    }
    /// Exposure of a compartment relative to blood (1.0 = blood).
    public func tropism(_ c: TissueCompartment) -> Double {
        switch c {
        case .blood: return 1.0
        case .spleen: return min(1.15, 0.72 + max(0, sizeNM - 60) * 0.004 + (ligand != .none ? 0.08 : 0))
        case .lymphNodes: return min(1.1, 0.95 - max(0, sizeNM - 60) * 0.0045 + (ligand != .none ? 0.12 : 0))
        }
    }
}

// MARK: - CAR design (Part 3)

public enum BinderAffinity: String, Codable, Sendable, CaseIterable {
    case low, medium, high
    public var title: String { rawValue.capitalized }
    public var potency: Double { [.low: 0.72, .medium: 0.92, .high: 1.12][self]! }
    public var exhaustion: Double { [.low: 0.25, .medium: 0.45, .high: 0.75][self]! }
    public var crs: Double { [.low: 0.8, .medium: 1.0, .high: 1.22][self]! }
}
public enum HingeKind: String, Codable, Sendable, CaseIterable {
    case shortCD8, longIgG4
    public var title: String { self == .shortCD8 ? "Short CD8α" : "Long IgG4" }
    public var potency: Double { self == .shortCD8 ? 1.0 : 1.06 }
}
public enum TMKind: String, Codable, Sendable, CaseIterable {
    case cd8, cd28
    public var title: String { self == .cd8 ? "CD8α TM" : "CD28 TM" }
}
public enum CostimKind: String, Codable, Sendable, CaseIterable {
    case cd28, bb41, icos
    public var title: String { [.cd28: "CD28", .bb41: "4-1BB", .icos: "ICOS"][self]! }
    public var potency: Double { [.cd28: 1.15, .bb41: 0.95, .icos: 1.03][self]! }
    public var persistence: Double { [.cd28: 0.55, .bb41: 1.15, .icos: 0.9][self]! }
    public var exhaustion: Double { [.cd28: 0.8, .bb41: 0.3, .icos: 0.5][self]! }
    public var crs: Double { [.cd28: 1.18, .bb41: 0.88, .icos: 1.0][self]! }
}
public enum CD3Kind: String, Codable, Sendable, CaseIterable {
    case full, tuned
    public var title: String { self == .full ? "CD3ζ full" : "CD3ζ tuned (1 ITAM)" }
    public var potency: Double { self == .full ? 1.05 : 0.9 }
    public var crs: Double { self == .full ? 1.05 : 0.78 }
    public var persistence: Double { self == .full ? 0.95 : 1.12 }
}

public struct CARDesign: Codable, Sendable, Equatable {
    public var affinity: BinderAffinity = .medium
    public var hinge: HingeKind = .shortCD8
    public var tm: TMKind = .cd8
    public var costim: CostimKind = .bb41
    public var cd3: CD3Kind = .full
    public var cargo: mRNACargo = .modified
    public var path: TherapyPath = .inVivo
    public init() {}
    public init(affinity: BinderAffinity = .medium, hinge: HingeKind = .shortCD8, tm: TMKind = .cd8,
                costim: CostimKind = .bb41, cd3: CD3Kind = .full, cargo: mRNACargo = .modified, path: TherapyPath = .inVivo) {
        self.affinity = affinity; self.hinge = hinge; self.tm = tm; self.costim = costim
        self.cd3 = cd3; self.cargo = cargo; self.path = path
    }
    public var potencyFactor: Double {
        var p = affinity.potency * hinge.potency * costim.potency * cd3.potency * cargo.peakMult
        if tm == .cd28 && costim == .cd28 { p *= 1.08 }
        return p
    }
    public var persistenceFactor: Double {
        // Cargo kinetics reused from TMCCSim: TMCC decay ×1.15 / ×0.75 / ×0.55 → persistence inverse.
        let cargoPersist = 1.0 / cargo.tmccDecayMult
        return costim.persistence * cd3.persistence * cargoPersist
    }
    public var exhaustionRisk: Double {
        var e = affinity.exhaustion * 0.5 + costim.exhaustion * 0.5
        if tm == .cd28 && costim == .cd28 { e += 0.15 }
        return min(1, e)
    }
    public var crsFactor: Double { affinity.crs * costim.crs * cd3.crs * cargo.crsSpikeOnMega }
}

// MARK: - Candidate

public struct Candidate: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    public var name: String
    public var version: Int = 1
    public var lnp: LNPDesign
    public var car: CARDesign
    public init(id: String, name: String, version: Int = 1, lnp: LNPDesign = LNPDesign(), car: CARDesign = CARDesign()) {
        self.id = id; self.name = name; self.version = version; self.lnp = lnp; self.car = car
    }
    /// Predicted traits 0...1 (bench prediction; experiments replace with Measured stamps).
    public var predictedDelivery: Double { min(1, lnp.delivery) }
    public var predictedPotency: Double { min(1.15, car.potencyFactor * lnp.delivery * lnp.ionizable.peakMult) }
    public var predictedPersistence: Double { min(1.2, car.persistenceFactor * lnp.stability) }
    public var feasibilityScore: Double {
        var f = 88.0
        if car.cargo == .circular { f -= 12 }
        f -= lnp.ligand.feasibilityCost + (lnp.ligandHighDensity && lnp.ligand != .none ? 6 : 0)
        if lnp.positiveCharge { f -= 5 }
        if car.path == .exVivo { f -= 4 }
        f -= abs(lnp.sizeNM - 90) * 0.08
        return max(20, min(98, f))
    }
    public func cloned(name: String) -> Candidate {
        Candidate(id: name, name: name, version: version + 1, lnp: lnp, car: car)
    }
}

// MARK: - Programs

public struct DiscoveryProgram: Codable, Sendable, Equatable, Identifiable {
    public var id: Int; public var title: String; public var antigen: String
    public var funding: Int; public var weeks: Int
    public var efficacyBar: Double; public var crsCapGrade: Double; public var windowBar: Double
    public var durabilityBar: Double; public var coverageBar: Double; public var feasibilityBar: Double
    public var rivalName: String; public var rivalScore: Double
    public static let all: [DiscoveryProgram] = [
        .init(id: 1, title: "CD19 B-cell", antigen: "CD19", funding: 120, weeks: 52, efficacyBar: 80, crsCapGrade: 2, windowBar: 2, durabilityBar: 30, coverageBar: 40, feasibilityBar: 50, rivalName: "Rival CEL-R1", rivalScore: 62),
        .init(id: 2, title: "CD19 relapsed", antigen: "CD19", funding: 110, weeks: 48, efficacyBar: 82, crsCapGrade: 2, windowBar: 2.5, durabilityBar: 35, coverageBar: 42, feasibilityBar: 52, rivalName: "Rival CEL-R2", rivalScore: 68),
        .init(id: 3, title: "BCMA myeloma-style", antigen: "BCMA", funding: 100, weeks: 44, efficacyBar: 84, crsCapGrade: 2, windowBar: 3, durabilityBar: 38, coverageBar: 50, feasibilityBar: 55, rivalName: "Rival CEL-R3", rivalScore: 74),
        .init(id: 4, title: "Solid-adjacent antigen", antigen: "Solid-adjacent", funding: 95, weeks: 40, efficacyBar: 85, crsCapGrade: 2, windowBar: 3, durabilityBar: 40, coverageBar: 50, feasibilityBar: 60, rivalName: "Rival CEL-R4", rivalScore: 79),
    ]
}

// MARK: - Experiments (Part 4)

public enum ExperimentType: String, Codable, Sendable, CaseIterable, Identifiable {
    case potency, crs, biodistribution, efficacy, durability, feasibility
    public var id: String { rawValue }
    public var title: String {
        [.potency: "In-vitro potency", .crs: "Cytokine / CRS challenge", .biodistribution: "Biodistribution",
         .efficacy: "In-vivo efficacy", .durability: "Durability / rechallenge", .feasibility: "Feasibility confirm"][self]!
    }
    public var icon: String {
        [.potency: "testtube.2", .crs: "heart.fill", .biodistribution: "circle.grid.3x3.fill",
         .efficacy: "scope", .durability: "clock.arrow.circlepath", .feasibility: "wrench.and.screwdriver.fill"][self]!
    }
    public var fundingCost: Int { [.potency: 6, .crs: 10, .biodistribution: 14, .efficacy: 20, .durability: 16, .feasibility: 8][self]! }
    public var weekCost: Int { [.potency: 1, .crs: 2, .biodistribution: 3, .efficacy: 4, .durability: 5, .feasibility: 2][self]! }
}

public enum Regimen: String, Codable, Sendable, CaseIterable {
    case single, repeat2, repeat3
    public var title: String { [.single: "Single dose", .repeat2: "Repeat ×2", .repeat3: "Repeat ×3"][self]! }
    public var doses: Int { [.single: 1, .repeat2: 2, .repeat3: 3][self]! }
    public var efficacyBonus: Double { [.single: 1.0, .repeat2: 1.07, .repeat3: 1.11][self]! }
    public var crsMult: Double { [.single: 1.0, .repeat2: 1.14, .repeat3: 1.27][self]! }
    public var durabilityBonus: Double { [.single: 1.0, .repeat2: 1.12, .repeat3: 1.2][self]! }
}

public struct ExperimentPlan: Codable, Sendable, Equatable {
    public var type: ExperimentType = .potency
    public var doseLevels: Int = 3        // 1...3 log-spaced levels actually run
    public var regimen: Regimen = .single
    public var steroidPremed: Bool = false
    public var sampleSpleen: Bool = true
    public var sampleLN: Bool = true
    public var replicate2: Bool = false
    public init() {}
    public var fundingCost: Int {
        var c = Double(type.fundingCost)
        if sampleSpleen { c += 3 }; if sampleLN { c += 3 }
        if replicate2 { c *= 1.5 }
        if type == .efficacy || type == .crs { c *= 0.7 + 0.3 * Double(doseLevels) / 1.5 }
        return Int(c.rounded())
    }
    public var weekCost: Int { type.weekCost + (replicate2 ? 1 : 0) }
    /// Whiskers narrow with replicates.
    public var confidenceWidth: Double { replicate2 ? 0.45 : 1.0 }
}

public struct ExperimentResult: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    public var candidateID: String
    public var candidateVersion: Int
    public var type: ExperimentType
    public var efficacyByDose: [Double]   // % burden reduction per dose level run
    public var crsByDose: [Double]        // peak CRS grade-band 0...4 per dose
    public var windowRatio: Double?       // toxic dose / effective dose
    public var peakCAR: Double            // PK Cmax (relative)
    public var day28Percent: Double       // % of peak at day 28
    public var reboundPercent: Double
    public var coverage: [String: Double] // compartment -> % of blood exposure
    public var feasibilityMeasured: Double?
    public var hypothesisHit: Bool
    public var summaryIcon: String
    public var fundingSpent: Int
    public var weeksSpent: Int
}

// MARK: - Dossier & nomination (Part 1.3 / Part 5)

public struct Dossier: Codable, Sendable, Equatable {
    public var results: [ExperimentResult] = []
    public init() {}
    public init(results: [ExperimentResult]) { self.results = results }
    public var latestEfficacy: ExperimentResult? { results.last { $0.type == .efficacy } }
    public var latestCRS: ExperimentResult? { results.last { $0.type == .crs } ?? results.last { $0.type == .efficacy } }
    public var latestDurability: ExperimentResult? { results.last { $0.type == .durability } }
    public var latestBio: ExperimentResult? { results.last { $0.type == .biodistribution } }
    public var latestFeasibility: ExperimentResult? { results.last { $0.type == .feasibility } }
    public var hasTwoDoseEfficacy: Bool { (latestEfficacy?.efficacyByDose.count ?? 0) >= 2 }
    public var bestEfficacy: Double { latestEfficacy?.efficacyByDose.max() ?? 0 }
    public var topDoseCRS: Double { latestCRS?.crsByDose.last ?? latestEfficacy?.crsByDose.last ?? 99 }
    public var windowRatio: Double { latestEfficacy?.windowRatio ?? 0 }
    public var durability: Double { latestDurability?.day28Percent ?? 0 }
    public var minCoverage: Double { latestBio?.coverage.values.min() ?? 0 }
    public var missingAxes: [String] {
        var m: [String] = []
        if !hasTwoDoseEfficacy { m.append("efficacy") }
        if latestCRS == nil { m.append("crs") }
        if latestEfficacy?.windowRatio == nil { m.append("window") }
        if latestDurability == nil { m.append("durability") }
        if latestBio == nil { m.append("coverage") }
        return m
    }
}

public struct NominationVerdict: Sendable, Equatable {
    public var nominatable: Bool
    public var missingAxes: [String]
    public var failingAxes: [String]
    public var score: Double
    public var stars: Int // 0 = Not Ready, 2 = Backup, 3 = Development Candidate
    public var title: String
}

public enum NominationEngine {
    public static func evaluate(candidate: Candidate, dossier: Dossier, program: DiscoveryProgram) -> NominationVerdict {
        let missing = dossier.missingAxes
        guard missing.isEmpty else {
            return NominationVerdict(nominatable: false, missingAxes: missing, failingAxes: [], score: 0, stars: 0, title: "Not Ready")
        }
        var failing: [String] = []
        if dossier.bestEfficacy < program.efficacyBar { failing.append("efficacy") }
        if dossier.topDoseCRS > program.crsCapGrade { failing.append("crs") }
        if dossier.windowRatio < program.windowBar { failing.append("window") }
        if dossier.durability < program.durabilityBar { failing.append("durability") }
        if dossier.minCoverage < program.coverageBar { failing.append("coverage") }
        let feas = dossier.latestFeasibility?.feasibilityMeasured ?? candidate.feasibilityScore
        if feas < program.feasibilityBar { failing.append("feasibility") }

        let effScore = min(1, dossier.bestEfficacy / 100) * 30
        let winScore = min(1, dossier.windowRatio / 4) * 25
        let durScore = min(1, dossier.durability / 60) * 20
        let covScore = min(1, dossier.minCoverage / 80) * 15
        let feasScore = min(1, feas / 100) * 10
        let crsPenalty = max(0, dossier.topDoseCRS - 1) * 6
        let score = max(0, effScore + winScore + durScore + covScore + feasScore - crsPenalty)
        if !failing.isEmpty {
            return NominationVerdict(nominatable: false, missingAxes: [], failingAxes: failing, score: score, stars: 0, title: "Not Ready")
        }
        let stars = score >= 80 ? 3 : (score >= 65 ? 2 : 0)
        return NominationVerdict(nominatable: stars > 0, missingAxes: [], failingAxes: [],
                                 score: score, stars: stars,
                                 title: stars == 3 ? "Development Candidate" : (stars == 2 ? "Backup Candidate" : "Not Ready"))
    }
}

// MARK: - Experiment engine (deterministic; reuses TMCCSim kinetics basis)

public enum HypothesisSlot: String, Codable, Sendable, CaseIterable {
    case delivery, persistence, safety
    public var title: String { [.delivery: "Delivery bet", .persistence: "Persistence bet", .safety: "Safety bet"][self]! }
}

public enum ExperimentEngine {
    /// Fixed dose multipliers for Low/Mid/High.
    public static let doseMultipliers: [Double] = [0.5, 1.0, 2.0]

    public static func run(candidate: Candidate, plan: ExperimentPlan, program: DiscoveryProgram,
                           hypothesis: HypothesisSlot = .delivery, sequence: Int) -> ExperimentResult {
        let c = candidate
        let steroidEff = plan.steroidPremed ? 0.94 : 1.0
        let steroidCRS = plan.steroidPremed ? 0.65 : 1.0  // steroid premed: CRS -35%
        let pathShove = c.car.path == .exVivo ? 1.12 : 1.0
        let basePotency = c.predictedPotency * pathShove * steroidEff * plan.regimen.efficacyBonus
        // Program difficulty gently raises the bar in later programs.
        let difficulty = 1.0 - Double(program.id - 1) * 0.04

        let levels = Array(doseMultipliers.prefix(max(1, min(3, plan.doseLevels))))
        var eff: [Double] = []; var crs: [Double] = []
        for d in levels {
            // Saturating dose-response (Hill-like), readable and deterministic.
            let e = 100 * (basePotency * d) / (basePotency * d + 0.40) * difficulty
            eff.append(min(98, max(2, e)))
            let g = 0.95 * pow(d, 1.25) * c.car.crsFactor * c.lnp.ionizable.crsMult
                * (1.25 - c.lnp.tolerability * 0.5) * steroidCRS * plan.regimen.crsMult
                * (c.car.path == .exVivo ? 1.18 : 1.0)
            crs.append(min(4, max(0.1, g)))
        }
        // Therapeutic window: dose where CRS hits grade 3 ÷ dose where efficacy hits 50%.
        let ed50 = 0.40 / max(0.15, basePotency)
        let crsK = 0.95 * c.car.crsFactor * c.lnp.ionizable.crsMult
            * (1.25 - c.lnp.tolerability * 0.5) * steroidCRS * plan.regimen.crsMult
            * (c.car.path == .exVivo ? 1.18 : 1.0)
        let tdGrade3 = pow(max(0.05, 3.0 / max(0.05, crsK)), 1 / 1.25)
        let window = (plan.type == .efficacy || plan.type == .crs) && plan.doseLevels >= 2
            ? min(6, max(0.4, tdGrade3 / ed50)) : nil

        let peak = basePotency * (levels.last ?? 1) * (1 + c.lnp.stability * 0.2)
        let day28 = min(92, max(4, 42 * c.predictedPersistence * plan.regimen.durabilityBonus
            * (1 - c.car.exhaustionRisk * 0.35) * (plan.type == .durability ? 1.0 : 0.85)))
        let rebound = max(2, 70 - day28 * 0.8 - eff.max()! * 0.2)
        var coverage: [String: Double] = [:]
        if plan.type == .biodistribution {
            coverage["blood"] = 100
            if plan.sampleSpleen { coverage["spleen"] = min(100, c.lnp.tropism(.spleen) * 100 * min(1.1, c.lnp.delivery + 0.25)).rounded() }
            if plan.sampleLN { coverage["lymphNodes"] = min(100, c.lnp.tropism(.lymphNodes) * 100 * min(1.1, c.lnp.delivery + 0.25)).rounded() }
        }
        let hit: Bool
        switch hypothesis {
        case .delivery: hit = c.lnp.delivery >= 0.75
        case .persistence: hit = day28 >= 30
        case .safety: hit = (crs.last ?? 9) <= 2
        }
        return ExperimentResult(
            id: "\(c.id)-v\(c.version)-\(plan.type.rawValue)-\(sequence)",
            candidateID: c.id, candidateVersion: c.version, type: plan.type,
            efficacyByDose: plan.type == .crs || plan.type == .biodistribution || plan.type == .feasibility ? [] : eff,
            crsByDose: plan.type == .biodistribution || plan.type == .feasibility ? [] : crs,
            windowRatio: window, peakCAR: (peak * 10).rounded() / 10,
            day28Percent: (day28 * 10).rounded() / 10, reboundPercent: (rebound * 10).rounded() / 10,
            coverage: coverage,
            feasibilityMeasured: plan.type == .feasibility ? c.feasibilityScore : nil,
            hypothesisHit: hit,
            summaryIcon: plan.type.icon, fundingSpent: plan.fundingCost, weeksSpent: plan.weekCost)
    }

    /// Chassis presets become bench starting templates (Part 2 guardrail).
    public static func template(for chassis: DoseType) -> LNPDesign {
        switch chassis {
        case .standardLNP: return LNPDesign()
        case .efficientLNP: return LNPDesign(fusogenicHelper: true, pegPercent: 1.5, sizeNM: 90)
        case .targetedLNP: return LNPDesign(fusogenicHelper: true, sizeNM: 60, ligand: .antiCD5)
        case .stealthLNP: return LNPDesign(ionizable: .slowRelease, cholesterolHigh: true, pegPercent: 3.0)
        }
    }
}
