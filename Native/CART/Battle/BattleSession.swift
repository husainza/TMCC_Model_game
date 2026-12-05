import Combine
import Foundation
import TMCCSim

/// Owns the simulation clock and wires input to sim actions.
@MainActor
final class BattleSession: ObservableObject {
    let simulation = Simulation()
    let input = InputRouter()

    @Published private(set) var tick: UInt64 = 0
    @Published private(set) var snapshot = RenderSnapshot()
    @Published var showTutorial = true

    private var displayLink: AnyCancellable?
    private var inputCancellable: AnyCancellable?
    private var lastDate = Date()

    var state: SimState { simulation.state }

    var canDeploy: Bool {
        !state.isPaused
            && state.phase != .won
            && state.phase != .lost
            && state.mRNA >= state.currentDose
    }

    var tmccBand: TMCCBand { TMCCBand.band(for: state.tmccLevel) }

    func start() {
        input.start()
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
    }

    func deploy() {
        guard canDeploy else { return }
        _ = simulation.deploy()
        showTutorial = false
        publish()
    }

    func setDose(_ dose: Double) {
        simulation.setDose(dose)
        publish()
    }

    func togglePause() {
        simulation.togglePause()
        publish()
    }

    func restart() {
        simulation.reset()
        showTutorial = true
        publish()
    }

    private func frame(at date: Date) {
        let dt = date.timeIntervalSince(lastDate)
        lastDate = date
        simulation.step(dt: dt)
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
            restart()
        case .doseUp:
            setDose(state.currentDose * 1.25)
        case .doseDown:
            setDose(state.currentDose / 1.25)
        case .pointerMoved, .primaryDown, .primaryUp:
            break
        }
    }
}
