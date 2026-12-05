import Combine
import Foundation
import TMCCSim

#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

/// Owns the simulation clock, audio, and input → campaign actions.
@MainActor
final class BattleSession: ObservableObject {
    private static let progressKey = "cart.maxUnlockedLevel"

    let simulation: Simulation
    let input = InputRouter()
    let audio = GameAudio()

    @Published private(set) var tick: UInt64 = 0
    @Published private(set) var snapshot = RenderSnapshot()
    @Published var showTutorial = true
    @Published var musicMuted = false

    private var displayLink: AnyCancellable?
    private var inputCancellable: AnyCancellable?
    private var lastDate = Date()
    private var lastPulseActive = false
    private var lastSurgeActive = false
    private var lastPhase: GamePhase = .loading
    private var lastKillCount = 0
#if os(iOS)
    private let lightHaptic = UIImpactFeedbackGenerator(style: .light)
    private let mediumHaptic = UIImpactFeedbackGenerator(style: .medium)
    private let heavyHaptic = UIImpactFeedbackGenerator(style: .heavy)
#endif

    init() {
        let unlocked = UserDefaults.standard.integer(forKey: Self.progressKey)
        let start = min(max(0, unlocked), CampaignLevel.totalLevels - 1)
        simulation = Simulation(levelIndex: start)
        // Always show a brief continue/start card so progress is obvious.
        showTutorial = true
        syncAccessibility()
    }

    var state: SimState { simulation.state }

    var canDeploy: Bool {
        guard !state.isPaused,
              state.phase != .won,
              state.phase != .lost,
              state.availableDoses.contains(state.doseType) else { return false }
        if state.mRNA >= state.effectiveDoseCost { return true }
        // Pulse window: allow partial dose once mRNA ≥ 10
        return state.pulseActive && state.mRNA >= 10
    }

    var tmccBand: TMCCBand { TMCCBand.band(for: state.tmccLevel) }

    func start() {
        syncAccessibility()
        input.start()
        audio.start()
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
#if os(iOS)
        simulation.setReduceMotion(UIAccessibility.isReduceMotionEnabled)
#elseif os(macOS)
        simulation.setReduceMotion(NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
#endif
    }

    func stop() {
        displayLink?.cancel()
        displayLink = nil
        inputCancellable?.cancel()
        inputCancellable = nil
        input.stop()
        audio.stop()
    }

    func deploy() {
        guard canDeploy else { return }
        let targeted = state.doseType == .targetedLNP
        let pulse = state.pulseActive
        guard simulation.deploy() else { return }
        showTutorial = false
        audio.playDeploy(targeted: targeted)
        if pulse {
            audio.playPulse()
            haptic(.heavy)
        } else {
            haptic(targeted ? .medium : .light)
        }
        publish()
    }

    func setDose(_ dose: Double) {
        simulation.setDose(dose)
        publish()
    }

    /// Snap to a preset dose, clamped to remaining mRNA for the active dose type.
    func setDosePreset(_ amount: Double) {
        let mult = max(0.01, state.doseType.costMultiplier)
        let affordable = state.mRNA / mult
        let capped = min(amount, max(10, affordable))
        setDose(capped)
    }

    func nudgeDose(factor: Double) {
        setDosePreset(state.currentDose * factor)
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
        simulation.togglePause()
        publish()
    }

    func toggleMusic() {
        musicMuted.toggle()
        audio.setMuted(musicMuted)
        publish()
    }

    func restartLevel() {
        simulation.reset(toLevel: state.levelIndex)
        showTutorial = state.levelIndex == 0
        lastPhase = .loading
        lastKillCount = 0
        publish()
    }

    func continueCampaign() {
        simulation.advanceOrRestart()
        showTutorial = false
        lastPhase = .loading
        lastKillCount = 0
        publish()
    }

    private func frame(at date: Date) {
        let dt = date.timeIntervalSince(lastDate)
        lastDate = date
        simulation.step(dt: dt)

        // Audio / haptic reactions to evolving systems
        if state.pulseActive, !lastPulseActive {
            audio.playPulse()
            haptic(.medium)
        }
        if state.surgeActive, !lastSurgeActive {
            audio.playSurge()
            haptic(.heavy)
        }
        if state.totalKills > lastKillCount { audio.playKill() }
        if state.phase == .won, lastPhase != .won {
            audio.playWin()
            haptic(.medium)
            persistProgressOnWin()
        }
        if state.phase == .lost, lastPhase != .lost {
            audio.playLose()
            haptic(.heavy)
        }

        audio.setIntensity(0.3 + state.tmccLevel * 0.35 + (state.surgeActive ? 0.25 : 0) + (state.pulseActive ? 0.2 : 0))

        lastPulseActive = state.pulseActive
        lastSurgeActive = state.surgeActive
        lastPhase = state.phase
        lastKillCount = state.totalKills
        publish()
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
        case .deploy:
            deploy()
        case .pause:
            togglePause()
        case .restart:
            restartLevel()
        case .doseUp:
            setDose(state.currentDose * 1.25)
        case .doseDown:
            setDose(state.currentDose / 1.25)
        case .cycleDose:
            cycleDoseType()
        case .pointerMoved, .primaryDown, .primaryUp:
            break
        }
    }

    private enum HapticKind { case light, medium, heavy }

    private func haptic(_ kind: HapticKind) {
#if os(iOS)
        guard !UIAccessibility.isReduceMotionEnabled else { return }
        switch kind {
        case .light: lightHaptic.impactOccurred(intensity: 0.7)
        case .medium: mediumHaptic.impactOccurred(intensity: 0.9)
        case .heavy: heavyHaptic.impactOccurred(intensity: 1.0)
        }
#endif
    }
}
