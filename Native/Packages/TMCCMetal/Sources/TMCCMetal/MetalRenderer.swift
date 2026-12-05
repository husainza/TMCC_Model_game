import CoreGraphics
import Foundation
import Metal
import MetalKit
import simd

/// Minimal Metal renderer: builds a clear/tint pipeline and draws one full-screen pass per frame.
public final class MetalRenderer: NSObject, MTKViewDelegate {
    public let device: MTLDevice
    private let commandQueue: MTLCommandQueue
    private var pipelineState: MTLRenderPipelineState?
    private var clearColor = SIMD4<Float>(0.04, 0.06, 0.10, 1)

    public init?(metalKitView: MTKView) {
        guard let device = metalKitView.device ?? MTLCreateSystemDefaultDevice(),
              let queue = device.makeCommandQueue() else {
            return nil
        }
        self.device = device
        self.commandQueue = queue
        super.init()

        metalKitView.device = device
        metalKitView.colorPixelFormat = .bgra8Unorm
        metalKitView.clearColor = MTLClearColor(red: 0.04, green: 0.06, blue: 0.10, alpha: 1)
        metalKitView.delegate = self
        metalKitView.enableSetNeedsDisplay = false
        metalKitView.isPaused = false
#if os(macOS)
        metalKitView.framebufferOnly = true
#endif

        buildPipeline(pixelFormat: metalKitView.colorPixelFormat)
    }

    public func setClearColor(_ color: SIMD4<Float>) {
        clearColor = color
    }

    private func buildPipeline(pixelFormat: MTLPixelFormat) {
        let library: MTLLibrary?
        if let bundleLib = try? device.makeDefaultLibrary(bundle: .module) {
            library = bundleLib
        } else {
            library = device.makeDefaultLibrary()
        }

        guard let library,
              let vertex = library.makeFunction(name: "clear_vertex"),
              let fragment = library.makeFunction(name: "clear_fragment") else {
            // Shader compile failed (e.g. opened without Metal toolchain) — MTKView still clears.
            pipelineState = nil
            return
        }

        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.vertexFunction = vertex
        descriptor.fragmentFunction = fragment
        descriptor.colorAttachments[0].pixelFormat = pixelFormat

        do {
            pipelineState = try device.makeRenderPipelineState(descriptor: descriptor)
        } catch {
            pipelineState = nil
        }
    }

    public func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {
        // Viewport scaling / camera hooks arrive with the particle renderer.
    }

    public func draw(in view: MTKView) {
        guard let drawable = view.currentDrawable,
              let descriptor = view.currentRenderPassDescriptor,
              let commandBuffer = commandQueue.makeCommandBuffer(),
              let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: descriptor) else {
            return
        }

        if let pipelineState {
            encoder.setRenderPipelineState(pipelineState)
            var color = clearColor
            encoder.setFragmentBytes(&color, length: MemoryLayout<SIMD4<Float>>.stride, index: 0)
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        }

        encoder.endEncoding()
        commandBuffer.present(drawable)
        commandBuffer.commit()
    }
}
