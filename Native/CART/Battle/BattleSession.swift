import Combine
import Foundation
import TMCCSim

/// Owns the simulation clock, audio, and input → campaign actions.
@MainActor
final class BattleSession: ObservableObject {
    let simulation = Simulation(levelIndex: 0)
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

    var state: SimState { simulation.state }

    var canDeploy: Bool {
        !state.isPaused
            && state.phase != .won
            && state.phase != .lost
            && state.mRNA >= state.effectiveDoseCost
            && state.availableDoses.contains(state.doseType)
    }

    var tmccBand: TMCCBand { TMCCBand.band(for: state.tmccLevel) }

    func start() {
        input.start()
        audio.start()
        lastDate = Date()
        snapshot = simulation.renderSnapshot()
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
        if pulse { audio.playPulse() }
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

        // Audio reactions to evolving systems
        if state.pulseActive, !lastPulseActive { audio.playPulse() }
        if state.surgeActive, !lastSurgeActive { audio.playSurge() }
        if state.totalKills > lastKillCount { audio.playKill() }
        if state.phase == .won, lastPhase != .won { audio.playWin() }
        if state.phase == .lost, lastPhase != .lost { audio.playLose() }

        audio.setIntensity(0.3 + state.tmccLevel * 0.35 + (state.surgeActive ? 0.25 : 0) + (state.pulseActive ? 0.2 : 0))

        lastPulseActive = state.pulseActive
        lastSurgeActive = state.surgeActive
        lastPhase = state.phase
        lastKillCount = state.totalKills
        publish()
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
}
