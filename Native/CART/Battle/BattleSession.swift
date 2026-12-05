import Combine
import Foundation
import TMCCSim

/// Owns the simulation clock and wires input stubs to sim actions.
@MainActor
final class BattleSession: ObservableObject {
    let simulation = Simulation()
    let input = InputRouter()

    @Published private(set) var tick: UInt64 = 0

    private var displayLink: AnyCancellable?
    private var inputCancellable: AnyCancellable?
    private var lastDate = Date()

    var canDeploy: Bool {
        simulation.state.mRNA >= simulation.state.currentDose
    }

    func start() {
        input.start()
        lastDate = Date()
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
        _ = simulation.deploy()
        objectWillChange.send()
    }

    private func frame(at date: Date) {
        let dt = date.timeIntervalSince(lastDate)
        lastDate = date
        simulation.step(dt: dt)
        tick &+= 1
        objectWillChange.send()
    }

    private func handle(_ event: InputEvent) {
        switch event {
        case .deploy:
            deploy()
        case .pause:
            // Pause menu shell arrives with Phase 1 polish.
            break
        case .pointerMoved, .primaryDown, .primaryUp:
            break
        }
    }
}
