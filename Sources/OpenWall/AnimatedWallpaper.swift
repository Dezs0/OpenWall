import AppKit
import Metal
import MetalKit
import QuartzCore
import simd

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

    /// Used by Music Sync; not listed in the gallery.
    static let music = AnimatedWallpaper(id: "music", name: "Music Sync")

    static func named(_ id: String) -> AnimatedWallpaper? {
        if id == music.id { return music }
        return all.first { $0.id == id }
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

extension MetalShaders {
    /// Renders one frame of an animated wallpaper offscreen (used for the desktop
    /// picture / lock screen). Returns nil if Metal is unavailable.
    static func renderStill(_ wallpaper: AnimatedWallpaper, width: Int, height: Int, time: Float = 40) -> CGImage? {
        guard width > 0, height > 0,
              let device, let queue, let pipeline = pipeline(for: wallpaper)
        else { return nil }
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm, width: width, height: height, mipmapped: false
        )
        descriptor.usage = [.renderTarget, .shaderRead]
        descriptor.storageMode = .shared
        guard let texture = device.makeTexture(descriptor: descriptor) else { return nil }

        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = texture
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1)

        guard let buffer = queue.makeCommandBuffer(),
              let encoder = buffer.makeRenderCommandEncoder(descriptor: pass)
        else { return nil }
        let palette = ShaderInputs.palette
        func color(_ i: Int) -> SIMD4<Float> {
            let c = palette[min(i, palette.count - 1)]
            return SIMD4(c.x, c.y, c.z, 1)
        }
        var uniforms = Uniforms(
            time: time,
            resolution: SIMD2(Float(width), Float(height)),
            mouse: SIMD2(0.5, 0.5),
            colors: (color(0), color(1), color(2), color(3), color(4))
        )
        encoder.setRenderPipelineState(pipeline)
        encoder.setFragmentBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
        buffer.commit()
        buffer.waitUntilCompleted()

        let bytesPerRow = width * 4
        var bytes = [UInt8](repeating: 0, count: bytesPerRow * height)
        bytes.withUnsafeMutableBytes { raw in
            texture.getBytes(
                raw.baseAddress!,
                bytesPerRow: bytesPerRow,
                from: MTLRegionMake2D(0, 0, width, height),
                mipmapLevel: 0
            )
        }
        guard let provider = CGDataProvider(data: Data(bytes) as CFData) else { return nil }
        return CGImage(
            width: width,
            height: height,
            bitsPerComponent: 8,
            bitsPerPixel: 32,
            bytesPerRow: bytesPerRow,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGBitmapInfo(rawValue: CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.noneSkipFirst.rawValue),
            provider: provider,
            decode: nil,
            shouldInterpolate: true,
            intent: .defaultIntent
        )
    }
}

/// Matches `struct Uniforms` in the Metal source:
/// time @0, resolution @8, mouse @16, colors @32 (5 × float4), 112 bytes.
private struct Uniforms {
    var time: Float
    var resolution: SIMD2<Float>
    var mouse: SIMD2<Float>
    var colors: (SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>)
}

private final class ShaderRenderer: NSObject, MTKViewDelegate {
    let pipeline: MTLRenderPipelineState
    let queue: MTLCommandQueue
    var speed: Float = 1
    private var elapsed: Float
    private var lastTimestamp: CFTimeInterval?
    private var mouse = SIMD2<Float>(0.5, 0.5)
    private var palette = ShaderInputs.palette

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
        // Clamp the step so a long hitch doesn't make the animation jump.
        let step = Float(min(now - (lastTimestamp ?? now), 0.25))
        elapsed += step * speed
        lastTimestamp = now
        updateInputs(in: view, step: step)

        guard let pass = view.currentRenderPassDescriptor,
              let drawable = view.currentDrawable,
              let buffer = queue.makeCommandBuffer(),
              let encoder = buffer.makeRenderCommandEncoder(descriptor: pass)
        else { return }

        func color(_ i: Int) -> SIMD4<Float> {
            let c = palette[min(i, palette.count - 1)]
            return SIMD4(c.x, c.y, c.z, 1)
        }
        var uniforms = Uniforms(
            time: elapsed,
            resolution: SIMD2(Float(view.drawableSize.width), Float(view.drawableSize.height)),
            mouse: mouse,
            colors: (color(0), color(1), color(2), color(3), color(4))
        )
        encoder.setRenderPipelineState(pipeline)
        encoder.setFragmentBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
        buffer.present(drawable)
        buffer.commit()
    }

    /// Eases the cursor position and the music palette toward their targets.
    private func updateInputs(in view: MTKView, step: Float) {
        var target = SIMD2<Float>(0.5, 0.5)
        if ShaderInputs.reactsToCursor, let window = view.window, view.bounds.width > 0, view.bounds.height > 0 {
            let inWindow = window.convertPoint(fromScreen: NSEvent.mouseLocation)
            let local = view.convert(inWindow, from: nil)
            let uv = SIMD2<Float>(Float(local.x / view.bounds.width), Float(local.y / view.bounds.height))
            target = simd_clamp(uv, SIMD2(repeating: -0.25), SIMD2(repeating: 1.25))
        }
        let ease = min(step * 2.5, 1)
        mouse += (target - mouse) * ease

        let colorEase = min(step * 1.2, 1)
        let goal = ShaderInputs.palette
        if palette.count != goal.count { palette = goal }
        for i in palette.indices {
            palette[i] += (goal[i] - palette[i]) * colorEase
        }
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
