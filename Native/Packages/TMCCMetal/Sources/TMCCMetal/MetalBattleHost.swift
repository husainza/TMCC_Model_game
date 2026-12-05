import SwiftUI
import Metal
import MetalKit

#if os(iOS)
import UIKit
public typealias PlatformViewRepresentable = UIViewRepresentable
#elseif os(macOS)
import AppKit
public typealias PlatformViewRepresentable = NSViewRepresentable
#endif

/// SwiftUI bridge that hosts an `MTKView` driven by `MetalRenderer`.
public struct MetalBattleHost: PlatformViewRepresentable {
    public init() {}

#if os(iOS)
    public func makeUIView(context: Context) -> MTKView {
        makeView(context: context)
    }

    public func updateUIView(_ uiView: MTKView, context: Context) {}
#elseif os(macOS)
    public func makeNSView(context: Context) -> MTKView {
        makeView(context: context)
    }

    public func updateNSView(_ nsView: MTKView, context: Context) {}
#endif

    private func makeView(context: Context) -> MTKView {
        let view = MTKView()
        view.device = MTLCreateSystemDefaultDevice()
        context.coordinator.renderer = MetalRenderer(metalKitView: view)
        return view
    }

    public func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    public final class Coordinator {
        var renderer: MetalRenderer?
    }
}
