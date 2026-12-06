import CoreGraphics
import Foundation
import Metal
import MetalKit
import QuartzCore
import simd
import TMCCSim

private struct FrameUniforms {
    var worldSize: SIMD2<Float>
    var viewportSize: SIMD2<Float>
    var tmcc: Float
    var shake: Float
    var time: Float
    var windowLevel: Float
    var crsLevel: Float
    var pad: Float
}

private struct SpriteInstanceGPU {
    var position: SIMD2<Float>
    var radius: Float
    var kind: Float
    var color: SIMD4<Float>
    var energy: Float
    var pad0: Float
    var pad1: Float
    var pad2: Float
}

/// Metal renderer: lit cell discs, sparks, TMCC grade, screen shake.
public final class MetalRenderer: NSObject, MTKViewDelegate {
    public let device: MTLDevice
    private let commandQueue: MTLCommandQueue
    private var backdropPipeline: MTLRenderPipelineState?
    private var cellPipeline: MTLRenderPipelineState?
    private var spriteBuffer: MTLBuffer?
    private var snapshot = RenderSnapshot()
    private var startTime = CACurrentMediaTime()
    private var viewport = CGSize(width: 1, height: 1)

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
        metalKitView.clearColor = MTLClearColor(red: 0.03, green: 0.05, blue: 0.09, alpha: 1)
        metalKitView.delegate = self
        metalKitView.enableSetNeedsDisplay = false
        metalKitView.isPaused = false
        metalKitView.sampleCount = 1
#if os(macOS)
        metalKitView.framebufferOnly = true
#endif

        buildPipelines(pixelFormat: metalKitView.colorPixelFormat)
    }

    public func update(snapshot: RenderSnapshot) {
        self.snapshot = snapshot
    }

    private func buildPipelines(pixelFormat: MTLPixelFormat) {
        let library: MTLLibrary?
        if let bundleLib = try? device.makeDefaultLibrary(bundle: .module) {
            library = bundleLib
        } else {
            library = device.makeDefaultLibrary()
        }
        guard let library else { return }

        if let v = library.makeFunction(name: "backdrop_vertex"),
           let f = library.makeFunction(name: "backdrop_fragment") {
            let d = MTLRenderPipelineDescriptor()
            d.vertexFunction = v
            d.fragmentFunction = f
            d.colorAttachments[0].pixelFormat = pixelFormat
            backdropPipeline = try? device.makeRenderPipelineState(descriptor: d)
        }

        if let v = library.makeFunction(name: "cell_vertex"),
           let f = library.makeFunction(name: "cell_fragment") {
            let d = MTLRenderPipelineDescriptor()
            d.vertexFunction = v
            d.fragmentFunction = f
            d.colorAttachments[0].pixelFormat = pixelFormat
            d.colorAttachments[0].isBlendingEnabled = true
            d.colorAttachments[0].rgbBlendOperation = .add
            d.colorAttachments[0].alphaBlendOperation = .add
            d.colorAttachments[0].sourceRGBBlendFactor = .sourceAlpha
            d.colorAttachments[0].destinationRGBBlendFactor = .oneMinusSourceAlpha
            d.colorAttachments[0].sourceAlphaBlendFactor = .one
            d.colorAttachments[0].destinationAlphaBlendFactor = .oneMinusSourceAlpha
            cellPipeline = try? device.makeRenderPipelineState(descriptor: d)
        }
    }

    public func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {
        viewport = size
    }

    public func draw(in view: MTKView) {
        guard let drawable = view.currentDrawable,
              let descriptor = view.currentRenderPassDescriptor,
              let commandBuffer = commandQueue.makeCommandBuffer(),
              let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: descriptor) else {
            return
        }

        var uniforms = FrameUniforms(
            worldSize: snapshot.worldSize,
            viewportSize: SIMD2(Float(viewport.width), Float(viewport.height)),
            tmcc: snapshot.tmccLevel,
            shake: snapshot.shake,
            time: Float(CACurrentMediaTime() - startTime),
            windowLevel: snapshot.windowLevel,
            crsLevel: snapshot.crsLevel,
            pad: 0
        )

        if let backdropPipeline {
            encoder.setRenderPipelineState(backdropPipeline)
            encoder.setFragmentBytes(&uniforms, length: MemoryLayout<FrameUniforms>.stride, index: 1)
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        }

        let sprites = snapshot.sprites
        if let cellPipeline, !sprites.isEmpty {
            let gpu = sprites.map {
                SpriteInstanceGPU(
                    position: $0.position,
                    radius: $0.radius,
                    kind: $0.kind,
                    color: $0.color,
                    energy: $0.energy,
                    pad0: $0.motif, pad1: 0, pad2: 0
                )
            }
            let byteCount = MemoryLayout<SpriteInstanceGPU>.stride * gpu.count
            if spriteBuffer == nil || spriteBuffer!.length < byteCount {
                spriteBuffer = device.makeBuffer(length: max(byteCount, 4096), options: .storageModeShared)
            }
            if let spriteBuffer {
                gpu.withUnsafeBytes { raw in
                    if let base = raw.baseAddress {
                        spriteBuffer.contents().copyMemory(from: base, byteCount: byteCount)
                    }
                }
                encoder.setRenderPipelineState(cellPipeline)
                encoder.setVertexBuffer(spriteBuffer, offset: 0, index: 0)
                encoder.setVertexBytes(&uniforms, length: MemoryLayout<FrameUniforms>.stride, index: 1)
                encoder.setFragmentBytes(&uniforms, length: MemoryLayout<FrameUniforms>.stride, index: 1)
                encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 6, instanceCount: gpu.count)
            }
        }

        encoder.endEncoding()
        commandBuffer.present(drawable)
        commandBuffer.commit()
    }
}
