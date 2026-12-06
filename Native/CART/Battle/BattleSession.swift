import Combine
import Foundation
import TMCCSim

#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

enum BoardingBeat: Int, CaseIterable {
    case brand = 0
    case deployPulse
    case convert
    case hunt
    case windowBeat
    case capBeat
    case surgeHint
    case winDemo
    case mapIntro

    var title: String {
        switch self {
        case .brand: return "Command the dose"
        case .deployPulse: return "Hit the pulse"
        case .convert: return "LNP → CAR-T"
        case .hunt: return "Clear the red"
        case .windowBeat: return "Stay in the band"
        case .capBeat: return "Dose has a cap"
        case .surgeHint: return "Watch the pressure"
        case .winDemo: return "How you win"
        case .mapIntro: return "48 stages"
        }
    }

    var prompt: String {
        switch self {
        case .brand:
            return "Green LNPs become cyan CAR-T that clear red B-cells."
        case .deployPulse:
            return "Tap the glowing bolt (or the field) while it’s green."
        case .convert:
            return "Watch green orbs turn cyan — that’s expression."
        case .hunt:
            return "Cyan hunts red. Drive red orbs to zero to win."
        case .windowBeat:
            return "Stay in the bright band. Huge deploys cook the field rose."
        case .capBeat:
            return "Each level gives only so much dose — the arc empties."
        case .surgeHint:
            return "When red floods in, TMCC rises and burns CAR-T faster. CRS is the rose storm."
        case .winDemo:
            return "Clear every red orb before time, rebound, or CRS collapse."
        case .mapIntro:
            return "Tier A 8×4 then Tier B depth · bosses every 4th · Ex vivo at World 3."
        }
    }

    var requiresDeploy: Bool { self == .deployPulse || self == .windowBeat || self == .capBeat }
}

/// Owns the simulation clock, audio, input, loadout, and campaign actions.
@MainActor
final class BattleSession: ObservableObject {
    private static let progressKey = "cart.maxUnlockedLevel"
    private static let boardingKey = "cart.boardingCompleted"
    private static let musicKey = "cart.musicMuted"
    private static let sfxKey = "cart.sfxMuted"
    private static let hapticsKey = "cart.hapticsEnabled"
    private static let reduceMotionKey = "cart.reduceMotionOverride"
    private static let qualityKey = "cart.qualityTier"
    private static let targetedUnlockKey = "cart.targetedUnlockSeen"
    private static let exVivoUnlockKey = "cart.exVivoUnlockSeen"
    private static let tierBUnlockKey = "cart.tierBUnlockSeen"
    private static let loadoutKey = "cart.loadout.v2"
    private static let depthHubKey = "cart.depthHubEnabled"

    let simulation: Simulation
    let input = InputRouter()
    let audio = GameAudio()

    @Published private(set) var tick: UInt64 = 0
    @Published private(set) var snapshot = RenderSnapshot()
    @Published var showBoarding = false
    @Published var boardingBeat: BoardingBeat = .brand
    @Published var showSettings = false
    @Published var showCampaignMap = false
    @Published var showTargetedUnlock = false
    @Published var showExVivoUnlock = false
    @Published var showTierBUnlock = false
    @Published var showLoadout = false
    @Published var showHowToWin = false
    @Published var showControlsSheet = false
    @Published var comboFlash: Int = 0
    @Published var juiceFlash: String? = nil
    @Published var draftLoadout: PlayerLoadout = .starter
    @Published var pendingLevelIndex: Int = 0
    @Published var depthHubEnabled = false

    @Published var musicMuted = false {
        didSet {
            UserDefaults.standard.set(musicMuted, forKey: Self.musicKey)
            audio.setMusicMuted(musicMuted)
        }
    }
    @Published var sfxMuted = false {
        didSet {
            UserDefaults.standard.set(sfxMuted, forKey: Self.sfxKey)
            audio.setSfxMuted(sfxMuted)
        }
    }
    @Published var hapticsEnabled = true {
        didSet { UserDefaults.standard.set(hapticsEnabled, forKey: Self.hapticsKey) }
    }
    @Published var reduceMotionOverride = false {
        didSet {
            UserDefaults.standard.set(reduceMotionOverride, forKey: Self.reduceMotionKey)
            syncAccessibility()
        }
    }
    @Published var qualityTier = 2 {
        didSet {
            UserDefaults.standard.set(qualityTier, forKey: Self.qualityKey)
            simulation.setQualityTier(qualityTier)
        }
    }

    private var displayLink: AnyCancellable?
    private var inputCancellable: AnyCancellable?
    private var lastDate = Date()
    private var lastPulseActive = false
    private var lastSurgeActive = false
    private var lastPhase: GamePhase = .loading
    private var lastKillCount = 0
    private var lastCombo = 0
    private var lastLNP = 0
    private var lastCART = 0
    private var lastCRSBand: CRSBand = .calm
    private var lastCRSTier: Int = 0
    private var lastTiming: PulseTiming = .off
    private var lastCRSHapticAt: Double = 0
    private var juiceClearTask: Task<Void, Never>?
    private var persistedLoadouts: [String: PlayerLoadout] = [:]
#if os(iOS)
    private let lightHaptic = UIImpactFeedbackGenerator(style: .light)
    private let mediumHaptic = UIImpactFeedbackGenerator(style: .medium)
    private let heavyHaptic = UIImpactFeedbackGenerator(style: .heavy)
    private let softHaptic = UIImpactFeedbackGenerator(style: .soft)
#endif

    init() {
        let unlocked = UserDefaults.standard.integer(forKey: Self.progressKey)
        let start = min(max(0, unlocked), CampaignLevel.totalLevels - 1)
        let store = Self.readPersistedLoadouts()
        persistedLoadouts = store
        let saved = Self.loadout(for: CampaignLevel.level(at: start), store: store)
        simulation = Simulation(levelIndex: start, loadout: saved)
        musicMuted = UserDefaults.standard.bool(forKey: Self.musicKey)
        sfxMuted = UserDefaults.standard.bool(forKey: Self.sfxKey)
        if UserDefaults.standard.object(forKey: Self.hapticsKey) == nil {
            hapticsEnabled = true
        } else {
            hapticsEnabled = UserDefaults.standard.bool(forKey: Self.hapticsKey)
        }
        reduceMotionOverride = UserDefaults.standard.bool(forKey: Self.reduceMotionKey)
        qualityTier = UserDefaults.standard.object(forKey: Self.qualityKey) as? Int ?? 2
        depthHubEnabled = UserDefaults.standard.bool(forKey: Self.depthHubKey)
            || unlocked > CampaignLevel.earlyTierBUnlockAfterIndex
        simulation.setQualityTier(qualityTier)
        showBoarding = !UserDefaults.standard.bool(forKey: Self.boardingKey)
        boardingBeat = .brand
        draftLoadout = saved
        pendingLevelIndex = start
        syncAccessibility()
        if showBoarding {
            simulation.beginBoardingSandbox()
        }
    }

    var state: SimState { simulation.state }
    var maxUnlockedLevel: Int {
        UserDefaults.standard.integer(forKey: Self.progressKey)
    }

    var canDeploy: Bool {
        guard !showSettings, !showCampaignMap, !showTargetedUnlock, !showExVivoUnlock,
              !showTierBUnlock, !showLoadout, !showHowToWin, !showControlsSheet else {
            return false
        }
        if showBoarding {
            guard boardingBeat == .deployPulse || boardingBeat == .hunt || boardingBeat == .winDemo
                    || boardingBeat == .windowBeat || boardingBeat == .capBeat else {
                return false
            }
        }
        guard !state.isPaused || showBoarding,
              state.phase != .won || showBoarding,
              state.phase != .lost || showBoarding else { return false }
        if state.deployBlockedByCap { return false }
        if state.loadout.path == .exVivo {
            return state.vialPips > 0 || state.doseCapRemaining >= TherapyPath.exVivoExposurePerCAR
        }
        if state.availableDoses.contains(state.doseType) {
            if state.mRNA >= state.effectiveDoseCost { return true }
            return state.pulseActive && state.mRNA >= 10
        }
        return false
    }

    var tmccBand: TMCCBand { TMCCBand.band(for: state.tmccLevel) }
    var currentLevel: CampaignLevel { CampaignLevel.level(at: state.levelIndex) }

    var appVersionLabel: String {
        let v = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0"
        let b = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "?"
        return "CAR-T \(v) (\(b)) · Celpreso"
    }

    func start() {
        syncAccessibility()
        input.start()
        audio.start()
        audio.setMusicMuted(musicMuted)
        audio.setSfxMuted(sfxMuted)
        lastDate = Date()
        snapshot = simulation.renderSnapshot()
#if os(iOS)
        lightHaptic.prepare()
        mediumHaptic.prepare()
        heavyHaptic.prepare()
        softHaptic.prepare()
#endif
        displayLink = Timer.publish(every: 1.0 / 60.0, on: .main, in: .common)
            .autoconnect()
            .sink { [weak self] date in
                self?.frame(at: date)
            }
        inputCancellable = input.events
            .receive(on: RunLoop.main)
            .sink { [weak self] event in
                self?.handle(event)
            }
    }

    func syncAccessibility() {
        var reduce = reduceMotionOverride
#if os(iOS)
        reduce = reduce || UIAccessibility.isReduceMotionEnabled
#elseif os(macOS)
        reduce = reduce || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
#endif
        simulation.setReduceMotion(reduce)
    }

    func stop() {
        displayLink?.cancel()
        displayLink = nil
        inputCancellable?.cancel()
        inputCancellable = nil
        input.stop()
        audio.stop()
        juiceClearTask?.cancel()
    }

    func deploy() {
        guard canDeploy else { return }
        let targeted = state.doseType == .targetedLNP
        let pulse = state.pulseActive
        let path = state.loadout.path
        guard simulation.deploy() else {
            if state.deployBlockedByCap {
                flashJuice("CAP")
                haptic(.heavy)
            }
            return
        }
        switch state.lastTiming {
        case .perfect: flashJuice("PERFECT")
        case .good: flashJuice(pulse ? "PULSE" : "DEPLOY")
        case .nearMiss: flashJuice("NEAR")
        case .off: flashJuice(path == .exVivo ? "EX VIVO" : "DEPLOY")
        }
        audio.playDeploy(targeted: targeted || path == .exVivo)
        if pulse {
            audio.playPulse()
            haptic(.heavy)
        } else {
            haptic(targeted ? .medium : .light)
        }
        if showBoarding, boardingBeat.requiresDeploy {
            advanceBoarding()
        }
        publish()
    }

    func setDose(_ dose: Double) {
        simulation.setDose(dose)
        publish()
    }

    func setDoseType(_ type: DoseType) {
        simulation.setDoseType(type)
        publish()
    }

    func cycleDoseType() {
        simulation.cycleDoseType()
        publish()
    }

    func midRunSwapChassis() {
        let doses = state.availableDoses
        guard let idx = doses.firstIndex(of: state.doseType) else { return }
        let next = doses[(idx + 1) % doses.count]
        if simulation.midRunSwap(chassis: next) {
            flashJuice("SWAP")
            persistLoadout(state.loadout)
            publish()
        }
    }

    func midRunSwapCargo() {
        let cargos = currentLevel.availableCargos
        guard let idx = cargos.firstIndex(of: state.loadout.cargo) else { return }
        let next = cargos[(idx + 1) % cargos.count]
        if simulation.midRunSwap(cargo: next) {
            flashJuice("CARGO")
            persistLoadout(state.loadout)
            publish()
        }
    }

    func togglePause() {
        guard !showBoarding else { return }
        if showSettings {
            closeSettings()
            return
        }
        if showCampaignMap {
            showCampaignMap = false
            publish()
            return
        }
        if showLoadout {
            return
        }
        simulation.togglePause()
        publish()
    }

    func openSettings() {
        showSettings = true
        if !state.isPaused, !showBoarding {
            simulation.togglePause()
        }
        publish()
    }

    func closeSettings() {
        showSettings = false
        showHowToWin = false
        showControlsSheet = false
        if state.isPaused, !showBoarding, state.phase != .won, state.phase != .lost, !showLoadout {
            simulation.togglePause()
        }
        publish()
    }

    func openMap() {
        showCampaignMap = true
        showSettings = false
        showLoadout = false
        if !state.isPaused, state.phase != .won, state.phase != .lost, !showBoarding {
            simulation.togglePause()
        }
        publish()
    }

    func closeMap() {
        showCampaignMap = false
        if state.isPaused, state.phase != .won, state.phase != .lost, !showBoarding, !showLoadout {
            simulation.togglePause()
        }
        publish()
    }

    func jumpToLevel(_ index: Int) {
        let unlocked = maxUnlockedLevel
        guard index <= unlocked else { return }
        // Tier B gate
        if index >= CampaignLevel.tierALevels {
            let canDepth = depthHubEnabled || unlocked > CampaignLevel.earlyTierBUnlockAfterIndex
                || unlocked >= CampaignLevel.tierALevels
            guard canDepth else { return }
        }
        showCampaignMap = false
        showBoarding = false
        pendingLevelIndex = index
        openLoadout(for: index)
    }

    func openLoadout(for index: Int) {
        pendingLevelIndex = index
        let level = CampaignLevel.level(at: index)
        draftLoadout = loadout(for: level)
        // W1-1 auto-starts with starter kit; loadout mandatory from W1-2.
        if index == 0 {
            draftLoadout = .starter
            confirmLoadout()
            return
        }
        showLoadout = true
        if !state.isPaused {
            simulation.togglePause()
        }
        publish()
    }

    func confirmLoadout() {
        let level = CampaignLevel.level(at: pendingLevelIndex)
        var kit = draftLoadout
        if let forced = level.forcedPath { kit.path = forced }
        if let forced = level.forcedTissue { kit.tissue = forced }
        persistLoadout(kit)
        showLoadout = false
        simulation.applyLoadout(kit)
        simulation.endBoardingSandbox(resumeLevel: pendingLevelIndex)
        maybeShowUnlocks()
        lastPhase = .loading
        lastKillCount = 0
        publish()
    }

    func resetLoadoutPrefs() {
        persistedLoadouts.removeAll()
        UserDefaults.standard.removeObject(forKey: Self.loadoutKey)
        draftLoadout = .starter
        publish()
    }

    func advanceBoarding() {
        guard showBoarding else { return }
        let all = BoardingBeat.allCases
        guard let idx = all.firstIndex(of: boardingBeat) else { return }
        if idx + 1 >= all.count {
            finishBoarding()
            return
        }
        let next = all[idx + 1]
        boardingBeat = next
        configureBeat(next)
        publish()
    }

    func skipBoarding() {
        finishBoarding()
    }

    func finishBoarding() {
        showBoarding = false
        boardingBeat = .brand
        UserDefaults.standard.set(true, forKey: Self.boardingKey)
        let resume = min(maxUnlockedLevel, CampaignLevel.totalLevels - 1)
        pendingLevelIndex = resume
        simulation.endBoardingSandbox(resumeLevel: resume)
        showCampaignMap = true
        maybeShowUnlocks()
        publish()
    }

    func reshowBoarding() {
        showSettings = false
        showCampaignMap = false
        showTargetedUnlock = false
        showExVivoUnlock = false
        showTierBUnlock = false
        showLoadout = false
        boardingBeat = .brand
        showBoarding = true
        simulation.beginBoardingSandbox()
        configureBeat(.brand)
        publish()
    }

    func dismissTargetedUnlock() {
        showTargetedUnlock = false
        UserDefaults.standard.set(true, forKey: Self.targetedUnlockKey)
        publish()
    }

    func dismissExVivoUnlock() {
        showExVivoUnlock = false
        UserDefaults.standard.set(true, forKey: Self.exVivoUnlockKey)
        publish()
    }

    func dismissTierBUnlock() {
        showTierBUnlock = false
        UserDefaults.standard.set(true, forKey: Self.tierBUnlockKey)
        depthHubEnabled = true
        UserDefaults.standard.set(true, forKey: Self.depthHubKey)
        publish()
    }

    func resetProgress() {
        UserDefaults.standard.set(0, forKey: Self.progressKey)
        UserDefaults.standard.set(false, forKey: Self.boardingKey)
        UserDefaults.standard.set(false, forKey: Self.targetedUnlockKey)
        UserDefaults.standard.set(false, forKey: Self.exVivoUnlockKey)
        UserDefaults.standard.set(false, forKey: Self.tierBUnlockKey)
        UserDefaults.standard.set(false, forKey: Self.depthHubKey)
        depthHubEnabled = false
        showSettings = false
        showCampaignMap = false
        reshowBoarding()
    }

    func restartLevel() {
        simulation.reset(toLevel: state.levelIndex)
        lastPhase = .loading
        lastKillCount = 0
        publish()
    }

    func continueCampaign() {
        let next = min(state.levelIndex + 1, CampaignLevel.totalLevels - 1)
        if state.phase == .won, state.levelIndex < CampaignLevel.totalLevels - 1 {
            openLoadout(for: next)
        } else {
            simulation.advanceOrRestart()
            lastPhase = .loading
            lastKillCount = 0
            maybeShowUnlocks()
            publish()
        }
    }

    private func configureBeat(_ beat: BoardingBeat) {
        switch beat {
        case .brand:
            break
        case .deployPulse:
            simulation.forcePulseNow(duration: 6)
            stateEnsureMRNA()
        case .convert:
            break
        case .hunt:
            stateEnsureMRNA()
        case .windowBeat:
            simulation.setDose(120)
            simulation.forcePulseNow(duration: 5)
            stateEnsureMRNA()
            flashJuice("WINDOW")
        case .capBeat:
            simulation.setDose(80)
            simulation.forcePulseNow(duration: 5)
            stateEnsureMRNA()
            flashJuice("CAP")
        case .surgeHint:
            flashJuice("CRS")
        case .winDemo:
            break
        case .mapIntro:
            break
        }
    }

    private func stateEnsureMRNA() {
        if state.mRNA < 80 {
            simulation.beginBoardingSandbox()
            simulation.forcePulseNow(duration: 6)
        }
    }

    private func maybeShowUnlocks() {
        if state.worldIndex >= 2,
           !UserDefaults.standard.bool(forKey: Self.targetedUnlockKey),
           state.availableDoses.contains(.targetedLNP) {
            showTargetedUnlock = true
        }
        if state.worldIndex >= 2,
           !UserDefaults.standard.bool(forKey: Self.exVivoUnlockKey),
           currentLevel.availablePaths.contains(.exVivo) {
            showExVivoUnlock = true
        }
        if (state.worldIndex >= 7 && state.levelInWorld >= 3)
            || maxUnlockedLevel > CampaignLevel.earlyTierBUnlockAfterIndex {
            if !UserDefaults.standard.bool(forKey: Self.tierBUnlockKey) {
                showTierBUnlock = true
                depthHubEnabled = true
                UserDefaults.standard.set(true, forKey: Self.depthHubKey)
            }
        }
    }

    private func flashJuice(_ text: String) {
        juiceFlash = text
        juiceClearTask?.cancel()
        juiceClearTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 550_000_000)
            if !Task.isCancelled { juiceFlash = nil }
        }
    }

    private func frame(at date: Date) {
        let dt = date.timeIntervalSince(lastDate)
        lastDate = date

        if showSettings || showCampaignMap || showTargetedUnlock || showExVivoUnlock
            || showTierBUnlock || showLoadout || showHowToWin || showControlsSheet {
            publish()
            return
        }

        let boardingFrozen: Set<BoardingBeat> = [.brand, .surgeHint, .mapIntro]
        if showBoarding, boardingFrozen.contains(boardingBeat) {
            publish()
            return
        }

        if showBoarding, boardingBeat == .deployPulse || boardingBeat == .windowBeat || boardingBeat == .capBeat,
           !state.pulseActive {
            simulation.forcePulseNow(duration: 5)
        }

        simulation.step(dt: dt)

        if showBoarding {
            updateBoardingProgress()
        }

        if state.pulseActive, !lastPulseActive {
            audio.playPulse()
            haptic(.medium)
            flashJuice("PULSE")
        }
        if state.surgeActive, !lastSurgeActive {
            audio.playSurge()
            haptic(.heavy)
        }
        if state.totalKills > lastKillCount {
            audio.playKill()
        }
        if state.combo > lastCombo, state.combo > 1 {
            comboFlash = state.combo
            flashJuice("×\(state.combo)")
        }
        if state.carTCount > lastCART, state.lnpCount < lastLNP {
            flashJuice("CAR-T")
            haptic(.light)
        }
        if state.crsBand != lastCRSBand {
            if state.crsBand == .warm { flashJuice("CRS↑") }
            if state.crsBand == .hot { flashJuice("CRS!") }
            if state.crsBand == .collapse { flashJuice("CRS") }
            lastCRSBand = state.crsBand
        }
        updateCRSHaptics()
        if state.lastTiming == .perfect, lastTiming != .perfect {
            haptic(.heavy)
        }
        lastTiming = state.lastTiming

        if !showBoarding {
            if state.phase == .won, lastPhase != .won {
                audio.playWin()
                haptic(.medium)
                persistProgressOnWin()
                maybeShowUnlocks()
            }
            if state.phase == .lost, lastPhase != .lost {
                audio.playLose()
                haptic(.heavy)
            }
        } else if state.phase == .won, boardingBeat == .winDemo || boardingBeat == .hunt {
            advanceBoarding()
            simulation.beginBoardingSandbox()
        }

        audio.setIntensity(
            0.3 + state.tmccLevel * 0.25 + state.crsLevel / 200
                + (state.surgeActive ? 0.2 : 0) + (state.pulseActive ? 0.15 : 0)
        )

        lastPulseActive = state.pulseActive
        lastSurgeActive = state.surgeActive
        lastPhase = state.phase
        lastKillCount = state.totalKills
        lastCombo = state.combo
        lastLNP = state.lnpCount
        lastCART = state.carTCount
        publish()
    }

    private func updateBoardingProgress() {
        switch boardingBeat {
        case .convert:
            if state.carTCount > 0 { advanceBoarding() }
        case .hunt:
            if state.totalKills > 0 { advanceBoarding() }
        case .winDemo:
            if state.bCellCount == 0 { advanceBoarding() }
        default:
            break
        }
    }

    private func persistProgressOnWin() {
        let next = min(state.levelIndex + 1, CampaignLevel.totalLevels - 1)
        let current = UserDefaults.standard.integer(forKey: Self.progressKey)
        if next > current {
            UserDefaults.standard.set(next, forKey: Self.progressKey)
        }
        if state.levelIndex >= CampaignLevel.earlyTierBUnlockAfterIndex {
            depthHubEnabled = true
            UserDefaults.standard.set(true, forKey: Self.depthHubKey)
        }
        if state.levelIndex >= CampaignLevel.tierALevels - 1 {
            depthHubEnabled = true
            UserDefaults.standard.set(true, forKey: Self.depthHubKey)
        }
    }

    private func publish() {
        snapshot = simulation.renderSnapshot()
        tick &+= 1
        objectWillChange.send()
    }

    private func handle(_ event: InputEvent) {
        switch event {
        case .deploy: deploy()
        case .pause: togglePause()
        case .restart: restartLevel()
        case .doseUp: setDose(state.currentDose * 1.25)
        case .doseDown: setDose(state.currentDose / 1.25)
        case .cycleDose: cycleDoseType()
        case .pointerMoved, .primaryDown, .primaryUp: break
        }
    }

    // MARK: - Loadout persistence

    private func loadoutKey(path: TherapyPath, tissue: TissueCompartment) -> String {
        "\(path.rawValue)|\(tissue.rawValue)"
    }

    private func loadout(for level: CampaignLevel) -> PlayerLoadout {
        Self.loadout(for: level, store: persistedLoadouts)
    }

    private static func loadout(for level: CampaignLevel, store: [String: PlayerLoadout]) -> PlayerLoadout {
        var kit = store["\(TherapyPath.inVivo.rawValue)|\(TissueCompartment.blood.rawValue)"] ?? .starter
        if let forced = level.forcedPath { kit.path = forced }
        else if let p = level.availablePaths.first { kit.path = store["\(p.rawValue)|\(kit.tissue.rawValue)"]?.path ?? p }
        if let forced = level.forcedTissue { kit.tissue = forced }
        let key = "\(kit.path.rawValue)|\(kit.tissue.rawValue)"
        if let saved = store[key] { kit = saved }
        if let forced = level.forcedPath { kit.path = forced }
        if let forced = level.forcedTissue { kit.tissue = forced }
        if !level.availableDoses.contains(kit.chassis) {
            kit.chassis = level.availableDoses.first ?? .standardLNP
        }
        if !level.availablePotencies.contains(kit.potency) {
            kit.potency = level.availablePotencies.first ?? .steady
        }
        if !level.availableCargos.contains(kit.cargo) {
            kit.cargo = level.availableCargos.first ?? .linear
        }
        if !level.availablePaths.contains(kit.path) {
            kit.path = level.availablePaths.first ?? .inVivo
        }
        if !level.availableTissues.contains(kit.tissue) {
            kit.tissue = level.availableTissues.first ?? .blood
        }
        return kit
    }

    private func persistLoadout(_ kit: PlayerLoadout) {
        let key = loadoutKey(path: kit.path, tissue: kit.tissue)
        persistedLoadouts[key] = kit
        if let data = try? JSONEncoder().encode(persistedLoadouts.mapValues { CodableLoadout($0) }) {
            UserDefaults.standard.set(data, forKey: Self.loadoutKey)
        }
    }

    private static func readPersistedLoadouts() -> [String: PlayerLoadout] {
        guard let data = UserDefaults.standard.data(forKey: loadoutKey),
              let decoded = try? JSONDecoder().decode([String: CodableLoadout].self, from: data) else {
            return [:]
        }
        return decoded.mapValues { $0.asLoadout() }
    }

    private enum HapticKind { case soft, light, medium, heavy }

    /// Progressive CRS telegraph: elevated ticks → warning pulses → critical heartbeat.
    private func updateCRSHaptics() {
        let crs = state.crsLevel
        let tier: Int
        if crs >= 86 { tier = 3 }
        else if crs >= 61 { tier = 2 }
        else if crs >= 31 { tier = 1 }
        else { tier = 0 }

        if tier > lastCRSTier {
            switch tier {
            case 1: haptic(.soft); flashJuice("CRS")
            case 2: haptic(.medium); flashJuice("CRS!")
            case 3: haptic(.heavy); flashJuice("CRS!!")
            default: break
            }
        }
        lastCRSTier = tier

        // Heartbeat cadence while Hot/Critical so the fill can be felt in time to react.
        let interval: Double
        switch tier {
        case 1: interval = 1.4
        case 2: interval = 0.85
        case 3: interval = 0.45
        default: return
        }
        if state.elapsedSeconds - lastCRSHapticAt >= interval {
            lastCRSHapticAt = state.elapsedSeconds
            haptic(tier >= 3 ? .heavy : (tier == 2 ? .medium : .soft))
        }
    }

    private func haptic(_ kind: HapticKind) {
#if os(iOS)
        guard hapticsEnabled else { return }
        guard !UIAccessibility.isReduceMotionEnabled, !reduceMotionOverride else { return }
        switch kind {
        case .soft: softHaptic.impactOccurred(intensity: 0.55)
        case .light: lightHaptic.impactOccurred(intensity: 0.7)
        case .medium: mediumHaptic.impactOccurred(intensity: 0.9)
        case .heavy: heavyHaptic.impactOccurred(intensity: 1.0)
        }
#endif
    }
}

private struct CodableLoadout: Codable {
    var path: String
    var tissue: String
    var chassis: String
    var potency: String
    var cargo: String

    init(_ l: PlayerLoadout) {
        path = l.path.rawValue
        tissue = l.tissue.rawValue
        chassis = l.chassis.rawValue
        potency = l.potency.rawValue
        cargo = l.cargo.rawValue
    }

    func asLoadout() -> PlayerLoadout {
        PlayerLoadout(
            path: TherapyPath(rawValue: path) ?? .inVivo,
            tissue: TissueCompartment(rawValue: tissue) ?? .blood,
            chassis: DoseType(rawValue: chassis) ?? .standardLNP,
            potency: CARPotency(rawValue: potency) ?? .steady,
            cargo: mRNACargo(rawValue: cargo) ?? .linear
        )
    }
}
