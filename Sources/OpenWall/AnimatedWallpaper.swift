import AppKit
import Metal
import MetalKit
import QuartzCore

/// A built-in, procedurally generated animated wallpaper.
struct AnimatedWallpaper: Identifiable, Hashable {
    let id: String
    let name: String

    var functionName: String { "ow_\(id)" }

    static let all: [AnimatedWallpaper] = [
        AnimatedWallpaper(id: "aurora", name: "Aurora"),
        AnimatedWallpaper(id: "blobs", name: "Gradient"),
        AnimatedWallpaper(id: "nebula", name: "Nebula"),
        AnimatedWallpaper(id: "waves", name: "Waves"),
        AnimatedWallpaper(id: "synthwave", name: "Synthwave"),
        AnimatedWallpaper(id: "lava", name: "Lava"),
        AnimatedWallpaper(id: "silk", name: "Silk"),
        AnimatedWallpaper(id: "plasma", name: "Plasma"),
    ]

    static func named(_ id: String) -> AnimatedWallpaper? {
        all.first { $0.id == id }
    }
}

/// Compiles the shader source once and caches one pipeline per wallpaper.
enum MetalShaders {
    static let device: MTLDevice? = MTLCreateSystemDefaultDevice()
    static let queue: MTLCommandQueue? = device?.makeCommandQueue()

    static let library: MTLLibrary? = {
        guard let device else { return nil }
        do {
            return try device.makeLibrary(source: ShaderSource.metal, options: nil)
        } catch {
            NSLog("OpenWall: shader compilation failed: \(error)")
            return nil
        }
    }()

    private static var pipelines: [String: MTLRenderPipelineState] = [:]

    static func pipeline(for wallpaper: AnimatedWallpaper) -> MTLRenderPipelineState? {
        if let cached = pipelines[wallpaper.id] { return cached }
        guard let device, let library,
              let vertex = library.makeFunction(name: "ow_vertex"),
              let fragment = library.makeFunction(name: wallpaper.functionName)
        else { return nil }
        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.vertexFunction = vertex
        descriptor.fragmentFunction = fragment
        descriptor.colorAttachments[0].pixelFormat = .bgra8Unorm
        do {
            let state = try device.makeRenderPipelineState(descriptor: descriptor)
            pipelines[wallpaper.id] = state
            return state
        } catch {
            NSLog("OpenWall: pipeline for \(wallpaper.id) failed: \(error)")
            return nil
        }
    }
}

/// Matches `struct Uniforms` in the Metal source (float, then float2 at offset 8).
private struct Uniforms {
    var time: Float
    var resolution: SIMD2<Float>
}

private final class ShaderRenderer: NSObject, MTKViewDelegate {
    let pipeline: MTLRenderPipelineState
    let queue: MTLCommandQueue
    var speed: Float = 1
    private var elapsed: Float
    private var lastTimestamp: CFTimeInterval?

    init(pipeline: MTLRenderPipelineState, queue: MTLCommandQueue) {
        self.pipeline = pipeline
        self.queue = queue
        // Start each screen at a different moment so displays don't mirror each other.
        self.elapsed = Float.random(in: 0...600)
    }

    func resetClock() {
        lastTimestamp = nil
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    func draw(in view: MTKView) {
        let now = CACurrentMediaTime()
        if let last = lastTimestamp {
            // Clamp the step so a long hitch doesn't make the animation jump.
            elapsed += Float(min(now - last, 0.25)) * speed
        }
        lastTimestamp = now

        guard let pass = view.currentRenderPassDescriptor,
              let drawable = view.currentDrawable,
              let buffer = queue.makeCommandBuffer(),
              let encoder = buffer.makeRenderCommandEncoder(descriptor: pass)
        else { return }

        var uniforms = Uniforms(
            time: elapsed,
            resolution: SIMD2(Float(view.drawableSize.width), Float(view.drawableSize.height))
        )
        encoder.setRenderPipelineState(pipeline)
        encoder.setFragmentBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
        buffer.present(drawable)
        buffer.commit()
    }
}

/// A Metal view that renders one animated wallpaper.
final class ShaderView: MTKView {
    private let renderer: ShaderRenderer

    /// Render at the screen's full pixel density. Off by default: the art is
    /// smooth, so rendering at 1x and letting the GPU scale up saves a lot of power.
    var highResolution = false {
        didSet { updateDrawableSize() }
    }

    var speed: Float {
        get { renderer.speed }
        set { renderer.speed = newValue }
    }

    init?(wallpaper: AnimatedWallpaper, framesPerSecond: Int) {
        guard let device = MetalShaders.device,
              let queue = MetalShaders.queue,
              let pipeline = MetalShaders.pipeline(for: wallpaper)
        else { return nil }
        renderer = ShaderRenderer(pipeline: pipeline, queue: queue)
        super.init(frame: .zero, device: device)
        colorPixelFormat = .bgra8Unorm
        framebufferOnly = true
        autoResizeDrawable = false
        enableSetNeedsDisplay = false
        preferredFramesPerSecond = framesPerSecond
        clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1)
        delegate = renderer
    }

    @available(*, unavailable)
    required init(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    func setPlaying(_ playing: Bool) {
        if playing {
            if isPaused { renderer.resetClock() }
            enableSetNeedsDisplay = false
            isPaused = false
        } else {
            isPaused = true
        }
    }

    /// Stops the animation and keeps showing a single still frame (used for gallery cards).
    func showStill() {
        isPaused = true
        enableSetNeedsDisplay = true
        needsDisplay = true
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        updateDrawableSize()
        if enableSetNeedsDisplay { needsDisplay = true }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        updateDrawableSize()
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        updateDrawableSize()
    }

    private func updateDrawableSize() {
        let scale = highResolution ? (window?.backingScaleFactor ?? 2) : 1
        drawableSize = CGSize(
            width: max(1, bounds.width * scale),
            height: max(1, bounds.height * scale)
        )
    }
}
