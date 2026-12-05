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
    case surgeHint
    case winDemo
    case mapIntro

    var title: String {
        switch self {
        case .brand: return "Command the dose"
        case .deployPulse: return "Hit the pulse"
        case .convert: return "LNP → CAR-T"
        case .hunt: return "Clear the red"
        case .surgeHint: return "Watch the pressure"
        case .winDemo: return "How you win"
        case .mapIntro: return "8 worlds"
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
        case .surgeHint:
            return "When red floods in, TMCC rises and burns CAR-T faster."
        case .winDemo:
            return "Clear every red orb before time runs out."
        case .mapIntro:
            return "32 stages · boss every 4th · Targeted LNP at World 3."
        }
    }

    var requiresDeploy: Bool { self == .deployPulse }
}

/// Owns the simulation clock, audio, and input → campaign actions.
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
    @Published var showHowToWin = false
    @Published var showControlsSheet = false
    @Published var comboFlash: Int = 0
    @Published var juiceFlash: String? = nil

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
    private var boardingConvertArmed = false
    private var juiceClearTask: Task<Void, Never>?
#if os(iOS)
    private let lightHaptic = UIImpactFeedbackGenerator(style: .light)
    private let mediumHaptic = UIImpactFeedbackGenerator(style: .medium)
    private let heavyHaptic = UIImpactFeedbackGenerator(style: .heavy)
#endif

    init() {
        let unlocked = UserDefaults.standard.integer(forKey: Self.progressKey)
        let start = min(max(0, unlocked), CampaignLevel.totalLevels - 1)
        simulation = Simulation(levelIndex: start)
        musicMuted = UserDefaults.standard.bool(forKey: Self.musicKey)
        sfxMuted = UserDefaults.standard.bool(forKey: Self.sfxKey)
        if UserDefaults.standard.object(forKey: Self.hapticsKey) == nil {
            hapticsEnabled = true
        } else {
            hapticsEnabled = UserDefaults.standard.bool(forKey: Self.hapticsKey)
        }
        reduceMotionOverride = UserDefaults.standard.bool(forKey: Self.reduceMotionKey)
        qualityTier = UserDefaults.standard.object(forKey: Self.qualityKey) as? Int ?? 2
        simulation.setQualityTier(qualityTier)
        showBoarding = !UserDefaults.standard.bool(forKey: Self.boardingKey)
        boardingBeat = .brand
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
        guard !showSettings, !showCampaignMap, !showTargetedUnlock, !showHowToWin, !showControlsSheet else {
            return false
        }
        if showBoarding {
            guard boardingBeat == .deployPulse || boardingBeat == .hunt || boardingBeat == .winDemo else {
                return false
            }
        }
        guard !state.isPaused || showBoarding,
              state.phase != .won || showBoarding,
              state.phase != .lost || showBoarding,
              state.availableDoses.contains(state.doseType) else { return false }
        if state.mRNA >= state.effectiveDoseCost { return true }
        return state.pulseActive && state.mRNA >= 10
    }

    var tmccBand: TMCCBand { TMCCBand.band(for: state.tmccLevel) }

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
        guard simulation.deploy() else { return }
        flashJuice(pulse ? "PULSE" : "DEPLOY")
        audio.playDeploy(targeted: targeted)
        if pulse {
            audio.playPulse()
            haptic(.heavy)
        } else {
            haptic(targeted ? .medium : .light)
        }
        if showBoarding, boardingBeat == .deployPulse {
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
        if state.isPaused, !showBoarding, state.phase != .won, state.phase != .lost {
            simulation.togglePause()
        }
        publish()
    }

    func openMap() {
        showCampaignMap = true
        showSettings = false
        if !state.isPaused, state.phase != .won, state.phase != .lost, !showBoarding {
            simulation.togglePause()
        }
        publish()
    }

    func closeMap() {
        showCampaignMap = false
        if state.isPaused, state.phase != .won, state.phase != .lost, !showBoarding {
            simulation.togglePause()
        }
        publish()
    }

    func jumpToLevel(_ index: Int) {
        let unlocked = maxUnlockedLevel
        guard index <= unlocked else { return }
        showCampaignMap = false
        showBoarding = false
        simulation.endBoardingSandbox(resumeLevel: index)
        maybeShowTargetedUnlock()
        lastPhase = .loading
        lastKillCount = 0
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
        simulation.endBoardingSandbox(resumeLevel: resume)
        showCampaignMap = true
        maybeShowTargetedUnlock()
        publish()
    }

    func reshowBoarding() {
        showSettings = false
        showCampaignMap = false
        showTargetedUnlock = false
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

    func resetProgress() {
        UserDefaults.standard.set(0, forKey: Self.progressKey)
        UserDefaults.standard.set(false, forKey: Self.boardingKey)
        UserDefaults.standard.set(false, forKey: Self.targetedUnlockKey)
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
        simulation.advanceOrRestart()
        lastPhase = .loading
        lastKillCount = 0
        maybeShowTargetedUnlock()
        publish()
    }

    private func configureBeat(_ beat: BoardingBeat) {
        switch beat {
        case .brand:
            break
        case .deployPulse:
            simulation.forcePulseNow(duration: 6)
            stateEnsureMRNA()
        case .convert:
            boardingConvertArmed = true
        case .hunt:
            stateEnsureMRNA()
        case .surgeHint:
            // Visual-only teaching; keep surges off in sandbox
            flashJuice("TMCC")
        case .winDemo:
            // Soft-clear remaining B so player sees win condition
            break
        case .mapIntro:
            break
        }
    }

    private func stateEnsureMRNA() {
        // Access via deploy affordance — top up through reset soft sandbox
        if state.mRNA < 80 {
            simulation.beginBoardingSandbox()
            simulation.forcePulseNow(duration: 6)
        }
    }

    private func maybeShowTargetedUnlock() {
        guard state.worldIndex >= 2 else { return }
        guard !UserDefaults.standard.bool(forKey: Self.targetedUnlockKey) else { return }
        guard state.availableDoses.contains(.targetedLNP) else { return }
        showTargetedUnlock = true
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

        if showSettings || showCampaignMap || showTargetedUnlock || showHowToWin || showControlsSheet {
            publish()
            return
        }

        // Boarding: brand / mapIntro are paused overlays; combat beats run sim
        let boardingFrozen: Set<BoardingBeat> = [.brand, .surgeHint, .mapIntro]
        if showBoarding, boardingFrozen.contains(boardingBeat) {
            if boardingBeat == .deployPulse {
                // keep pulse alive
            }
            publish()
            return
        }

        if showBoarding, boardingBeat == .deployPulse, !state.pulseActive {
            simulation.forcePulseNow(duration: 5)
        }

        simulation.step(dt: dt)

        // Boarding progression watches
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
        // Convert juice
        if state.carTCount > lastCART, state.lnpCount < lastLNP {
            flashJuice("CAR-T")
            haptic(.light)
        }

        if !showBoarding {
            if state.phase == .won, lastPhase != .won {
                audio.playWin()
                haptic(.medium)
                persistProgressOnWin()
            }
            if state.phase == .lost, lastPhase != .lost {
                audio.playLose()
                haptic(.heavy)
            }
        } else if state.phase == .won, boardingBeat == .winDemo || boardingBeat == .hunt {
            // Teach win without leaving boarding
            advanceBoarding()
            simulation.beginBoardingSandbox()
        }

        audio.setIntensity(0.3 + state.tmccLevel * 0.35 + (state.surgeActive ? 0.25 : 0) + (state.pulseActive ? 0.2 : 0))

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

    private enum HapticKind { case light, medium, heavy }

    private func haptic(_ kind: HapticKind) {
#if os(iOS)
        guard hapticsEnabled else { return }
        guard !UIAccessibility.isReduceMotionEnabled, !reduceMotionOverride else { return }
        switch kind {
        case .light: lightHaptic.impactOccurred(intensity: 0.7)
        case .medium: mediumHaptic.impactOccurred(intensity: 0.9)
        case .heavy: heavyHaptic.impactOccurred(intensity: 1.0)
        }
#endif
    }
}
