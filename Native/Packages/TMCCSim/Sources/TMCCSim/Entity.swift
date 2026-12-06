import Foundation
import simd

public enum EntityKind: UInt8, Sendable, Equatable {
    case lnp = 0
    case carT = 1
    case bCell = 2
    case spark = 3
    case powerUp = 4
}

/// Lightweight simulation particle (world units ≈ points in a 1000×600 field).
public struct Entity: Sendable, Equatable {
    public var id: UInt32
    public var kind: EntityKind
    public var position: SIMD2<Float>
    public var velocity: SIMD2<Float>
    public var radius: Float
    public var life: Float
    public var maxLife: Float
    public var killCount: Int
    public var maxKills: Int
    public var targetID: UInt32?
    public var age: Float
    /// Targeted LNPs home toward dense B-cell clusters before expressing.
    public var isTargeted: Bool
    /// Ex vivo CAR-T read with a white inner pip.
    public var isExVivo: Bool
    /// Stage-4 boss seed orb.
    public var isBossAnchor: Bool
    public var cargo: mRNACargo
    public var tmccDecayMult: Float
    public var powerUp: PowerUpID?
    /// Expression delay remaining before hunt (cargo ramp).
    public var expressionDelay: Float

    public init(
        id: UInt32,
        kind: EntityKind,
        position: SIMD2<Float>,
        velocity: SIMD2<Float> = .zero,
        radius: Float,
        life: Float,
        killCount: Int = 0,
        maxKills: Int = 3,
        targetID: UInt32? = nil,
        age: Float = 0,
        isTargeted: Bool = false,
        isExVivo: Bool = false,
        isBossAnchor: Bool = false,
        cargo: mRNACargo = .linear,
        tmccDecayMult: Float = 1,
        powerUp: PowerUpID? = nil,
        expressionDelay: Float = 0
    ) {
        self.id = id
        self.kind = kind
        self.position = position
        self.velocity = velocity
        self.radius = radius
        self.life = life
        self.maxLife = life
        self.killCount = killCount
        self.maxKills = maxKills
        self.targetID = targetID
        self.age = age
        self.isTargeted = isTargeted
        self.isExVivo = isExVivo
        self.isBossAnchor = isBossAnchor
        self.cargo = cargo
        self.tmccDecayMult = tmccDecayMult
        self.powerUp = powerUp
        self.expressionDelay = expressionDelay
    }

    public var isAlive: Bool { life > 0 }

    public var alpha: Float {
        switch kind {
        case .bCell: return 1
        case .spark: return max(0, life / max(0.001, maxLife))
        case .powerUp: return 0.85 + 0.15 * sin(age * 6)
        default: return max(0.15, min(1, life / max(0.001, maxLife)))
        }
    }
}

/// GPU-friendly sprite snapshot for the Metal renderer.
public struct RenderSprite: Sendable, Equatable {
    public var position: SIMD2<Float>
    public var radius: Float
    public var color: SIMD4<Float>
    public var kind: Float
    public var energy: Float
    /// Motif id for Metal silhouettes: 0 disc, 1 hex LNP, 2 spike B, 3 chevron CAR, 4 diamond power, 5 ex-vivo ring.
    public var motif: Float

    public init(
        position: SIMD2<Float>,
        radius: Float,
        color: SIMD4<Float>,
        kind: Float,
        energy: Float,
        motif: Float = 0
    ) {
        self.position = position
        self.radius = radius
        self.color = color
        self.kind = kind
        self.energy = energy
        self.motif = motif
    }
}

public struct HuntLink: Sendable, Equatable {
    public var from: SIMD2<Float>
    public var to: SIMD2<Float>
    public init(from: SIMD2<Float>, to: SIMD2<Float>) {
        self.from = from
        self.to = to
    }
}

public struct RenderSnapshot: Sendable, Equatable {
    public var sprites: [RenderSprite]
    public var links: [HuntLink]
    public var tmccLevel: Float
    public var shake: Float
    public var worldSize: SIMD2<Float>
    /// 0…1 therapeutic window meter for playfield wash.
    public var windowLevel: Float
    /// 0…100 CRS meter for rose storm wash.
    public var crsLevel: Float
    /// Field slow factor (1 = normal, <1 = chrono).
    public var fieldSlow: Float

    public init(
        sprites: [RenderSprite] = [],
        links: [HuntLink] = [],
        tmccLevel: Float = 0,
        shake: Float = 0,
        worldSize: SIMD2<Float> = SIMD2(1000, 600),
        windowLevel: Float = 0.5,
        crsLevel: Float = 0,
        fieldSlow: Float = 1
    ) {
        self.sprites = sprites
        self.links = links
        self.tmccLevel = tmccLevel
        self.shake = shake
        self.worldSize = worldSize
        self.windowLevel = windowLevel
        self.crsLevel = crsLevel
        self.fieldSlow = fieldSlow
    }
}
