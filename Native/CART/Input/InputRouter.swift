import Combine
import Foundation
import GameController

#if os(macOS)
import AppKit
#endif

public enum InputEvent: Sendable, Equatable {
    case deploy
    case pause
    case pointerMoved(x: Double, y: Double)
    case primaryDown
    case primaryUp
}

/// Cross-platform input stubs: keyboard (Mac), touch later, Game Controller hooks now.
@MainActor
public final class InputRouter: ObservableObject {
    public let events = PassthroughSubject<InputEvent, Never>()

    private var keyboardMonitor: Any?
    private var controllerObservers: [Any] = []
    private var connectedControllers: [GCController] = []

    public init() {}

    public func start() {
        observeControllers()
#if os(macOS)
        installMacKeyboardMonitor()
#endif
    }

    public func stop() {
#if os(macOS)
        if let keyboardMonitor {
            NSEvent.removeMonitor(keyboardMonitor)
            self.keyboardMonitor = nil
        }
#endif
        for observer in controllerObservers {
            NotificationCenter.default.removeObserver(observer)
        }
        controllerObservers.removeAll()
        connectedControllers.removeAll()
    }

    public func emit(_ event: InputEvent) {
        events.send(event)
    }

    private func observeControllers() {
        let connect = NotificationCenter.default.addObserver(
            forName: .GCControllerDidConnect,
            object: nil,
            queue: .main
        ) { [weak self] note in
            Task { @MainActor in
                guard let self, let controller = note.object as? GCController else { return }
                self.attach(controller)
            }
        }
        let disconnect = NotificationCenter.default.addObserver(
            forName: .GCControllerDidDisconnect,
            object: nil,
            queue: .main
        ) { [weak self] note in
            Task { @MainActor in
                guard let self, let controller = note.object as? GCController else { return }
                self.connectedControllers.removeAll {
                    ObjectIdentifier($0) == ObjectIdentifier(controller)
                }
            }
        }
        controllerObservers = [connect, disconnect]
        GCController.controllers().forEach(attach)
    }

    private func attach(_ controller: GCController) {
        let already = connectedControllers.contains {
            ObjectIdentifier($0) == ObjectIdentifier(controller)
        }
        if !already {
            connectedControllers.append(controller)
        }

        // v1 hooks: A / buttonA → deploy; Menu / Options → pause.
        if let gamepad = controller.extendedGamepad {
            gamepad.buttonA.pressedChangedHandler = { [weak self] _, _, pressed in
                guard pressed else { return }
                Task { @MainActor in self?.emit(.deploy) }
            }
            gamepad.buttonMenu.pressedChangedHandler = { [weak self] _, _, pressed in
                guard pressed else { return }
                Task { @MainActor in self?.emit(.pause) }
            }
        } else if let micro = controller.microGamepad {
            micro.buttonA.pressedChangedHandler = { [weak self] _, _, pressed in
                guard pressed else { return }
                Task { @MainActor in self?.emit(.deploy) }
            }
        }
    }

#if os(macOS)
    private func installMacKeyboardMonitor() {
        keyboardMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            switch event.charactersIgnoringModifiers?.lowercased() {
            case " ":
                self.emit(.deploy)
                return nil
            case "p":
                self.emit(.pause)
                return nil
            default:
                return event
            }
        }
    }
#endif
}
