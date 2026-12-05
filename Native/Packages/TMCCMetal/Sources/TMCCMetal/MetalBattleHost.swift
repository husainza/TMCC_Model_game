import SwiftUI
import Metal
import MetalKit
import TMCCSim

#if os(iOS)
import UIKit
public typealias PlatformViewRepresentable = UIViewRepresentable
#elseif os(macOS)
import AppKit
public typealias PlatformViewRepresentable = NSViewRepresentable
#endif

/// SwiftUI bridge that hosts an `MTKView` driven by `MetalRenderer`.
public struct MetalBattleHost: PlatformViewRepresentable {
    public var snapshot: RenderSnapshot

    public init(snapshot: RenderSnapshot) {
        self.snapshot = snapshot
    }

#if os(iOS)
    public func makeUIView(context: Context) -> MTKView {
        makeView(context: context)
    }

    public func updateUIView(_ uiView: MTKView, context: Context) {
        context.coordinator.renderer?.update(snapshot: snapshot)
    }
#elseif os(macOS)
    public func makeNSView(context: Context) -> MTKView {
        makeView(context: context)
    }

    public func updateNSView(_ nsView: MTKView, context: Context) {
        context.coordinator.renderer?.update(snapshot: snapshot)
    }
#endif

    private func makeView(context: Context) -> MTKView {
        let view = MTKView()
        view.device = MTLCreateSystemDefaultDevice()
        // Let SwiftUI overlays own all taps (deploy / HUD). Metal is display-only.
#if os(iOS)
        view.isUserInteractionEnabled = false
#elseif os(macOS)
        view.isPaused = false
#endif
        let renderer = MetalRenderer(metalKitView: view)
        renderer?.update(snapshot: snapshot)
        context.coordinator.renderer = renderer
        return view
    }

    public func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    public final class Coordinator {
        var renderer: MetalRenderer?
    }
}
