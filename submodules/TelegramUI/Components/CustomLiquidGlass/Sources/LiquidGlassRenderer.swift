import Metal
import MetalKit
import simd
import QuartzCore
import UIKit

class LiquidGlassRenderer {
    private let device: MTLDevice
    private let commandQueue: MTLCommandQueue
    private let library: MTLLibrary
    
    private var bgPipeline: MTLRenderPipelineState?
    private var vBlurPipeline: MTLRenderPipelineState?
    private var hBlurPipeline: MTLRenderPipelineState?
    private var mainPipeline: MTLRenderPipelineState?
    private var mainPipelinePixelFormat: MTLPixelFormat?
    
    private var bgTexture: MTLTexture?
    private var vBlurTexture: MTLTexture?
    private var hBlurTexture: MTLTexture?
    
    private var backgroundImageTexture: MTLTexture?
    
    private var renderTargetPixelFormat: MTLPixelFormat = .rgba16Float
    
    private var linearSampler: MTLSamplerState?
    
    private var vertexBuffer: MTLBuffer?
    
    var parameters = LiquidGlassRendererParameters()
    
    private var mousePositionInitialized = false
    
    init(device: MTLDevice) throws {
        do {
            self.device = device
            
            guard let commandQueue = device.makeCommandQueue() else {
                throw NSError(domain: "LiquidGlassRenderer", code: 1, userInfo: [NSLocalizedDescriptionKey: "Failed to create command queue"])
            }
            self.commandQueue = commandQueue
            
            let mainBundle = Bundle(for: LiquidGlassRenderer.self)
            guard let path = mainBundle.path(forResource: "CustomLiquidGlassMetalSourcesBundle", ofType: "bundle") else {
                throw NSError(domain: "LiquidGlassRenderer", code: 2, userInfo: [NSLocalizedDescriptionKey: "Failed to find Metal sources bundle"])
            }
            guard let bundle = Bundle(path: path) else {
                throw NSError(domain: "LiquidGlassRenderer", code: 3, userInfo: [NSLocalizedDescriptionKey: "Failed to load Metal sources bundle"])
            }
            guard let library = try? device.makeDefaultLibrary(bundle: bundle) else {
                throw NSError(domain: "LiquidGlassRenderer", code: 4, userInfo: [NSLocalizedDescriptionKey: "Failed to create Metal library from bundle"])
            }
            self.library = library
            
            try setupPipelines()
            
            setupSamplers()
            
            setupVertexBuffer()
            
            parameters.computeBlurWeights()
        } catch {
            throw error
        }
    }
    
    private func setupPipelines() throws {
        let vertexFunction = library.makeFunction(name: "vertex_main")
        
        guard let vertexFunction = vertexFunction else {
            throw NSError(domain: "LiquidGlassRenderer", code: 3, userInfo: [NSLocalizedDescriptionKey: "vertex_main function not found"])
        }
        
        let bgFragmentFunction = library.makeFunction(name: "fragment_bg")
        guard bgFragmentFunction != nil else {
            throw NSError(domain: "LiquidGlassRenderer", code: 4, userInfo: [NSLocalizedDescriptionKey: "fragment_bg function not found"])
        }
        bgPipeline = try createPipeline(vertexFunction: vertexFunction, fragmentFunction: bgFragmentFunction, pixelFormat: renderTargetPixelFormat)
        
        let vBlurFragmentFunction = library.makeFunction(name: "fragment_bg_vblur")
        guard vBlurFragmentFunction != nil else {
            throw NSError(domain: "LiquidGlassRenderer", code: 5, userInfo: [NSLocalizedDescriptionKey: "fragment_bg_vblur function not found"])
        }
        vBlurPipeline = try createPipeline(vertexFunction: vertexFunction, fragmentFunction: vBlurFragmentFunction, pixelFormat: renderTargetPixelFormat)
        
        let hBlurFragmentFunction = library.makeFunction(name: "fragment_bg_hblur")
        guard hBlurFragmentFunction != nil else {
            throw NSError(domain: "LiquidGlassRenderer", code: 6, userInfo: [NSLocalizedDescriptionKey: "fragment_bg_hblur function not found"])
        }
        hBlurPipeline = try createPipeline(vertexFunction: vertexFunction, fragmentFunction: hBlurFragmentFunction, pixelFormat: renderTargetPixelFormat)
        
        let mainFragmentFunction = library.makeFunction(name: "fragment_main")
        guard mainFragmentFunction != nil else {
            throw NSError(domain: "LiquidGlassRenderer", code: 7, userInfo: [NSLocalizedDescriptionKey: "fragment_main function not found"])
        }
        mainPipeline = try createPipeline(vertexFunction: vertexFunction, fragmentFunction: mainFragmentFunction, pixelFormat: .bgra8Unorm)
    }
    
    private func createPipeline(vertexFunction: MTLFunction?, fragmentFunction: MTLFunction?, pixelFormat: MTLPixelFormat) throws -> MTLRenderPipelineState {
        guard let vertexFunction = vertexFunction,
              let fragmentFunction = fragmentFunction else {
            throw NSError(domain: "LiquidGlassRenderer", code: 3, userInfo: [NSLocalizedDescriptionKey: "Shader function is nil"])
        }
        
        let vertexDescriptor = MTLVertexDescriptor()
        vertexDescriptor.attributes[0].format = .float2
        vertexDescriptor.attributes[0].offset = 0
        vertexDescriptor.attributes[0].bufferIndex = 0
        vertexDescriptor.layouts[0].stride = MemoryLayout<Float>.size * 2
        vertexDescriptor.layouts[0].stepRate = 1
        vertexDescriptor.layouts[0].stepFunction = .perVertex
        
        let pipelineDescriptor = MTLRenderPipelineDescriptor()
        pipelineDescriptor.vertexFunction = vertexFunction
        pipelineDescriptor.fragmentFunction = fragmentFunction
        pipelineDescriptor.vertexDescriptor = vertexDescriptor
        pipelineDescriptor.colorAttachments[0].pixelFormat = pixelFormat
        
        do {
            let pipeline = try device.makeRenderPipelineState(descriptor: pipelineDescriptor)
            return pipeline
        } catch {
            throw error
        }
    }
    
    private func setupSamplers() {
        let samplerDescriptor = MTLSamplerDescriptor()
        samplerDescriptor.minFilter = .linear
        samplerDescriptor.magFilter = .linear
        samplerDescriptor.sAddressMode = .clampToEdge
        samplerDescriptor.tAddressMode = .clampToEdge
        linearSampler = device.makeSamplerState(descriptor: samplerDescriptor)
    }
    
    private func setupVertexBuffer() {
        let vertices: [Float] = [
            -1, -1,
             1, -1,
            -1,  1,
             1,  1
        ]
        vertexBuffer = device.makeBuffer(bytes: vertices, length: vertices.count * MemoryLayout<Float>.size, options: [])
    }
    
    func resize(widthPixels: Int = 10, heightPixels: Int = 10) {
        var pixelFormat: MTLPixelFormat = .rgba16Float
        let textureDescriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: pixelFormat,
            width: widthPixels,
            height: heightPixels,
            mipmapped: false
        )
        textureDescriptor.usage = [.renderTarget, .shaderRead]
        
        bgTexture = device.makeTexture(descriptor: textureDescriptor)
        
        if bgTexture == nil {
            pixelFormat = .rgba8Unorm
            textureDescriptor.pixelFormat = pixelFormat
            bgTexture = device.makeTexture(descriptor: textureDescriptor)
        }
        
        if bgTexture == nil {
            return
        }
        
        renderTargetPixelFormat = pixelFormat
        vBlurTexture = device.makeTexture(descriptor: textureDescriptor)
        hBlurTexture = device.makeTexture(descriptor: textureDescriptor)
        
        if renderTargetPixelFormat != .rgba16Float {
            try? setupPipelines()
        }
        
        let newResolution = SIMD2<Float>(Float(widthPixels), Float(heightPixels))
        let oldResolution = parameters.resolutionPixels
        let isDefaultResolution = oldResolution.x == 0 && oldResolution.y == 0
        let isRealSize = widthPixels != 0 || heightPixels != 0
        let resolutionChanged = oldResolution.x != newResolution.x || oldResolution.y != newResolution.y
        
        parameters.resolutionPixels = newResolution
        
        if !mousePositionInitialized || (isDefaultResolution && isRealSize) || resolutionChanged {
            let centerXPixels = newResolution.x * 0.5
            let centerYPixels = newResolution.y * 0.5
            parameters.mouseSpring = SIMD2<Float>(centerXPixels, centerYPixels)
            parameters.mouse = SIMD2<Float>(centerXPixels, centerYPixels)
            mousePositionInitialized = true
        }
        
        let viewWidthInPoints = Float(widthPixels) / parameters.dpr
        let viewHeightInPoints = Float(heightPixels) / parameters.dpr
        
        if (parameters.shapeWidthPoints == 0 && parameters.shapeHeightPoints == 0) {
            parameters.shapeRoundness = 2
            parameters.shapeWidthPoints = min(parameters.shapeWidthPoints, parameters.shapeHeightPoints)
        }
        if parameters.shapeWidthPoints == 0 {
            parameters.shapeWidthPoints = max(viewWidthInPoints, 20)
        }
        if parameters.shapeHeightPoints == 0 {
            parameters.shapeHeightPoints = max(viewHeightInPoints, 20)
        }
    }
    
    public var onRenderComplete: (() -> Void)?
    
    func render(to drawable: CAMetalDrawable) {
        if parameters.blurWeights.isEmpty {
            parameters.computeBlurWeights()
        }
        
        guard let commandBuffer = commandQueue.makeCommandBuffer() else {
            return
        }
        
        guard let bgPipeline = bgPipeline,
              let vBlurPipeline = vBlurPipeline,
              let hBlurPipeline = hBlurPipeline,
              let vertexBuffer = vertexBuffer,
              let linearSampler = linearSampler else {
            return
        }
        
        if bgTexture == nil || vBlurTexture == nil || hBlurTexture == nil {
            let size = drawable.texture.width > 0 && drawable.texture.height > 0 ?
                (Int(drawable.texture.width), Int(drawable.texture.height)) :
                (10, 10)
            if size.0 > 0 && size.1 > 0 {
                resize(widthPixels: size.0, heightPixels: size.1)
            }
        }
        
        guard let bgRenderTexture = self.bgTexture,
              let vBlurTexture = vBlurTexture,
              let hBlurTexture = hBlurTexture else {
            return
        }
        
        let bgPassDescriptor = MTLRenderPassDescriptor()
        bgPassDescriptor.colorAttachments[0].texture = bgRenderTexture
        bgPassDescriptor.colorAttachments[0].loadAction = .clear
        bgPassDescriptor.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        bgPassDescriptor.colorAttachments[0].storeAction = .store
        
        if let bgEncoder = commandBuffer.makeRenderCommandEncoder(descriptor: bgPassDescriptor) {
            bgEncoder.setRenderPipelineState(bgPipeline)
            bgEncoder.setVertexBuffer(vertexBuffer, offset: 0, index: 0)
            
            var resolution = parameters.resolutionPixels
            var dpr = parameters.dpr
            var mouse = parameters.mouse
            var mouseSpring = parameters.mouseSpring
            var shapeWidth = parameters.shapeWidthPoints
            var shapeHeight = parameters.shapeHeightPoints
            var shapeRadius = parameters.shapeRadius
            var shapeRoundness = parameters.shapeRoundness
            var shadowExpand = parameters.shadowExpand
            var shadowFactor = parameters.shadowFactor / 100.0  // Normalize from 0-100 to 0-1
            var shadowPosition = parameters.shadowPosition
            var bgType = Int32(parameters.bgType)
            var bgTextureRatio = parameters.bgTextureRatio
            var bgTextureReady = Int32(parameters.bgTextureReady ? 1 : 0)
            var bgTextureScrollOffset = parameters.bgTextureScrollOffset
            bgEncoder.setFragmentBytes(&resolution, length: MemoryLayout<SIMD2<Float>>.size, index: 0)
            bgEncoder.setFragmentBytes(&dpr, length: MemoryLayout<Float>.size, index: 1)
            bgEncoder.setFragmentBytes(&mouse, length: MemoryLayout<SIMD2<Float>>.size, index: 2)
            bgEncoder.setFragmentBytes(&mouseSpring, length: MemoryLayout<SIMD2<Float>>.size, index: 3)
            bgEncoder.setFragmentBytes(&shapeWidth, length: MemoryLayout<Float>.size, index: 4)
            bgEncoder.setFragmentBytes(&shapeHeight, length: MemoryLayout<Float>.size, index: 5)
            bgEncoder.setFragmentBytes(&shapeRadius, length: MemoryLayout<Float>.size, index: 6)
            bgEncoder.setFragmentBytes(&shapeRoundness, length: MemoryLayout<Float>.size, index: 7)
            bgEncoder.setFragmentBytes(&shadowExpand, length: MemoryLayout<Float>.size, index: 8)
            bgEncoder.setFragmentBytes(&shadowFactor, length: MemoryLayout<Float>.size, index: 9)
            bgEncoder.setFragmentBytes(&shadowPosition, length: MemoryLayout<SIMD2<Float>>.size, index: 10)
            bgEncoder.setFragmentBytes(&bgType, length: MemoryLayout<Int32>.size, index: 11)
            bgEncoder.setFragmentBytes(&bgTextureRatio, length: MemoryLayout<Float>.size, index: 12)
            bgEncoder.setFragmentBytes(&bgTextureReady, length: MemoryLayout<Int32>.size, index: 13)
            bgEncoder.setFragmentBytes(&bgTextureScrollOffset, length: MemoryLayout<SIMD2<Float>>.size, index: 14)
            
            if bgType >= 3 && bgTextureReady == 1 {
                if let bgImageTex = backgroundImageTexture {
                    bgEncoder.setFragmentTexture(bgImageTex, index: 0)
                } else {
                    if let bgTex = self.bgTexture {
                        bgEncoder.setFragmentTexture(bgTex, index: 0)
                    }
                }
            } else {
                if let bgTex = self.bgTexture {
                    bgEncoder.setFragmentTexture(bgTex, index: 0)
                } else {
                    let textureDescriptor = MTLTextureDescriptor.texture2DDescriptor(
                        pixelFormat: .rgba8Unorm,
                        width: 1,
                        height: 1,
                        mipmapped: false
                    )
                    if let dummyTexture = device.makeTexture(descriptor: textureDescriptor) {
                        bgEncoder.setFragmentTexture(dummyTexture, index: 0)
                    }
                }
            }
            bgEncoder.setFragmentSamplerState(linearSampler, index: 0)
            
            bgEncoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
            bgEncoder.endEncoding()
        } else {
            return
        }
        
        let vBlurPassDescriptor = MTLRenderPassDescriptor()
        vBlurPassDescriptor.colorAttachments[0].texture = vBlurTexture
        vBlurPassDescriptor.colorAttachments[0].loadAction = .clear
        vBlurPassDescriptor.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        vBlurPassDescriptor.colorAttachments[0].storeAction = .store
        
        if let vBlurEncoder = commandBuffer.makeRenderCommandEncoder(descriptor: vBlurPassDescriptor) {
            vBlurEncoder.setRenderPipelineState(vBlurPipeline)
            vBlurEncoder.setVertexBuffer(vertexBuffer, offset: 0, index: 0)
            
            var resolution = parameters.resolutionPixels
            var blurRadius = Int32(parameters.blurRadius)
            var blurWeights = parameters.blurWeights
            
            if blurWeights.isEmpty {
                parameters.computeBlurWeights()
                blurWeights = parameters.blurWeights
            }
            
            let requiredWeights = max(blurRadius + 1, 1)
            if blurWeights.count < requiredWeights {
                parameters.computeBlurWeights()
                blurWeights = parameters.blurWeights
            }
            
            vBlurEncoder.setFragmentBytes(&resolution, length: MemoryLayout<SIMD2<Float>>.size, index: 0)
            vBlurEncoder.setFragmentBytes(&blurRadius, length: MemoryLayout<Int32>.size, index: 1)
            
            guard !blurWeights.isEmpty else {
                vBlurEncoder.endEncoding()
                commandBuffer.commit()
                return
            }
            
            blurWeights.withUnsafeBufferPointer { buffer in
                guard let baseAddress = buffer.baseAddress, buffer.count > 0 else {
                    return
                }
                vBlurEncoder.setFragmentBytes(baseAddress, length: buffer.count * MemoryLayout<Float>.size, index: 2)
            }
            vBlurEncoder.setFragmentTexture(bgRenderTexture, index: 0)
            vBlurEncoder.setFragmentSamplerState(linearSampler, index: 0)
            
            vBlurEncoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
            vBlurEncoder.endEncoding()
        } else {
            return
        }
        
        let hBlurPassDescriptor = MTLRenderPassDescriptor()
        hBlurPassDescriptor.colorAttachments[0].texture = hBlurTexture
        hBlurPassDescriptor.colorAttachments[0].loadAction = .clear
        hBlurPassDescriptor.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        hBlurPassDescriptor.colorAttachments[0].storeAction = .store
        
        if let hBlurEncoder = commandBuffer.makeRenderCommandEncoder(descriptor: hBlurPassDescriptor) {
            hBlurEncoder.setRenderPipelineState(hBlurPipeline)
            hBlurEncoder.setVertexBuffer(vertexBuffer, offset: 0, index: 0)
            
            var resolution = parameters.resolutionPixels
            var blurRadius = Int32(parameters.blurRadius)
            var blurWeights = parameters.blurWeights
            
            if blurWeights.isEmpty {
                parameters.computeBlurWeights()
                blurWeights = parameters.blurWeights
            }
            
            let requiredWeights = max(blurRadius + 1, 1)
            if blurWeights.count < requiredWeights {
                parameters.computeBlurWeights()
                blurWeights = parameters.blurWeights
            }
            
            hBlurEncoder.setFragmentBytes(&resolution, length: MemoryLayout<SIMD2<Float>>.size, index: 0)
            hBlurEncoder.setFragmentBytes(&blurRadius, length: MemoryLayout<Int32>.size, index: 1)
            
            guard !blurWeights.isEmpty else {
                hBlurEncoder.endEncoding()
                commandBuffer.commit()
                return
            }
            
            blurWeights.withUnsafeBufferPointer { buffer in
                guard let baseAddress = buffer.baseAddress, buffer.count > 0 else {
                    return
                }
                hBlurEncoder.setFragmentBytes(baseAddress, length: buffer.count * MemoryLayout<Float>.size, index: 2)
            }
            hBlurEncoder.setFragmentTexture(vBlurTexture, index: 0)
            hBlurEncoder.setFragmentSamplerState(linearSampler, index: 0)
            
            hBlurEncoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
            hBlurEncoder.endEncoding()
        } else {
            return
        }
        
        let mainPassDescriptor = MTLRenderPassDescriptor()
        mainPassDescriptor.colorAttachments[0].texture = drawable.texture
        mainPassDescriptor.colorAttachments[0].loadAction = .clear
        mainPassDescriptor.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1)
        mainPassDescriptor.colorAttachments[0].storeAction = .store
        
        let drawablePixelFormat = drawable.texture.pixelFormat
        guard let mainPipelineToUse = getOrCreateMainPipeline(pixelFormat: drawablePixelFormat) else {
            commandBuffer.commit()
            return
        }
        
        if let mainEncoder = commandBuffer.makeRenderCommandEncoder(descriptor: mainPassDescriptor) {
            mainEncoder.setRenderPipelineState(mainPipelineToUse)
            mainEncoder.setVertexBuffer(vertexBuffer, offset: 0, index: 0)
            
            var resolution = parameters.resolutionPixels
            var dpr = parameters.dpr
            var mouse = parameters.mouse
            var mouseSpring = parameters.mouseSpring
            var shapeWidth = parameters.shapeWidthPoints
            var shapeHeight = parameters.shapeHeightPoints
            var shapeRadius = parameters.shapeRadius
            var shapeRoundness = parameters.shapeRoundness
            var tint = parameters.tint
            var refThickness = parameters.refThickness
            var refFactor = parameters.refFactor
            var refDispersion = parameters.refDispersion
            var refFresnelRange = parameters.refFresnelRange
            var refFresnelFactor = parameters.refFresnelFactor / 100.0  // Normalize from 0-100 to 0-1
            var refFresnelHardness = parameters.refFresnelHardness / 100.0  // Normalize from 0-100 to 0-1
            var glareRange = parameters.glareRange
            var glareConvergence = parameters.glareConvergence / 100.0  // Normalize from 0-100 to 0-1
            var glareOppositeFactor = parameters.glareOppositeFactor / 100.0  // Normalize from 0-100 to 0-1
            var glareFactor = parameters.glareFactor / 100.0  // Normalize from 0-120 to 0-1.2
            var glareHardness = parameters.glareHardness / 100.0  // Normalize from 0-100 to 0-1
            var glareAngle = parameters.glareAngle * Float.pi / 180.0
            var blurEdge = Int32(parameters.blurEdge ? 1 : 0)
            var step = Int32(parameters.step)
            mainEncoder.setFragmentBytes(&resolution, length: MemoryLayout<SIMD2<Float>>.size, index: 0)
            mainEncoder.setFragmentBytes(&dpr, length: MemoryLayout<Float>.size, index: 1)
            mainEncoder.setFragmentBytes(&mouse, length: MemoryLayout<SIMD2<Float>>.size, index: 2)
            mainEncoder.setFragmentBytes(&mouseSpring, length: MemoryLayout<SIMD2<Float>>.size, index: 3)
            mainEncoder.setFragmentBytes(&shapeWidth, length: MemoryLayout<Float>.size, index: 4)
            mainEncoder.setFragmentBytes(&shapeHeight, length: MemoryLayout<Float>.size, index: 5)
            mainEncoder.setFragmentBytes(&shapeRadius, length: MemoryLayout<Float>.size, index: 6)
            mainEncoder.setFragmentBytes(&shapeRoundness, length: MemoryLayout<Float>.size, index: 7)
            mainEncoder.setFragmentBytes(&tint, length: MemoryLayout<SIMD4<Float>>.size, index: 8)
            mainEncoder.setFragmentBytes(&refThickness, length: MemoryLayout<Float>.size, index: 9)
            mainEncoder.setFragmentBytes(&refFactor, length: MemoryLayout<Float>.size, index: 10)
            mainEncoder.setFragmentBytes(&refDispersion, length: MemoryLayout<Float>.size, index: 11)
            mainEncoder.setFragmentBytes(&refFresnelRange, length: MemoryLayout<Float>.size, index: 12)
            mainEncoder.setFragmentBytes(&refFresnelFactor, length: MemoryLayout<Float>.size, index: 13)
            mainEncoder.setFragmentBytes(&refFresnelHardness, length: MemoryLayout<Float>.size, index: 14)
            mainEncoder.setFragmentBytes(&glareRange, length: MemoryLayout<Float>.size, index: 15)
            mainEncoder.setFragmentBytes(&glareConvergence, length: MemoryLayout<Float>.size, index: 16)
            mainEncoder.setFragmentBytes(&glareOppositeFactor, length: MemoryLayout<Float>.size, index: 17)
            mainEncoder.setFragmentBytes(&glareFactor, length: MemoryLayout<Float>.size, index: 18)
            mainEncoder.setFragmentBytes(&glareHardness, length: MemoryLayout<Float>.size, index: 19)
            mainEncoder.setFragmentBytes(&glareAngle, length: MemoryLayout<Float>.size, index: 20)
            mainEncoder.setFragmentBytes(&blurEdge, length: MemoryLayout<Int32>.size, index: 21)
            mainEncoder.setFragmentBytes(&step, length: MemoryLayout<Int32>.size, index: 22)
            
            mainEncoder.setFragmentTexture(hBlurTexture, index: 0)
            mainEncoder.setFragmentTexture(bgRenderTexture, index: 1)
            mainEncoder.setFragmentSamplerState(linearSampler, index: 0)
            mainEncoder.setFragmentSamplerState(linearSampler, index: 1)
            
            mainEncoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
            mainEncoder.endEncoding()
        } else {
            return
        }
        
        commandBuffer.present(drawable)
        
        commandBuffer.addCompletedHandler { [weak self] _ in
            DispatchQueue.main.async {
                self?.onRenderComplete?()
            }
        }
        
        commandBuffer.commit()
    }
    
    func loadBackgroundImage(image: UIImage) {
        guard let cgImage = image.cgImage else {
            return
        }
        
        let widthPixels = cgImage.width
        let heightPixels = cgImage.height
        let bytesPerPixel = 4
        let bytesPerRow = bytesPerPixel * widthPixels
        let bitsPerComponent = 8
        
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let context = CGContext(
            data: nil,
            width: widthPixels,
            height: heightPixels,
            bitsPerComponent: bitsPerComponent,
            bytesPerRow: bytesPerRow,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return
        }
        
        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: widthPixels, height: heightPixels))
        
        guard let pixelData = context.data else {
            return
        }
        
        let textureDescriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .rgba8Unorm,
            width: widthPixels,
            height: heightPixels,
            mipmapped: false
        )
        textureDescriptor.usage = [.shaderRead]
        
        guard let texture = device.makeTexture(descriptor: textureDescriptor) else {
            return
        }
        
        let region = MTLRegionMake2D(0, 0, widthPixels, heightPixels)
        texture.replace(region: region, mipmapLevel: 0, withBytes: pixelData, bytesPerRow: bytesPerRow)
        
        backgroundImageTexture = texture
        
        parameters.bgTextureRatio = Float(widthPixels) / Float(heightPixels)
        parameters.bgTextureReady = true
        parameters.bgType = 7
    }
    
    private func getOrCreateMainPipeline(pixelFormat: MTLPixelFormat) -> MTLRenderPipelineState? {
        if let existingPipeline = mainPipeline,
           let cachedFormat = mainPipelinePixelFormat,
           cachedFormat == pixelFormat {
            return existingPipeline
        }
        
        let vertexFunction = library.makeFunction(name: "vertex_main")
        let mainFragmentFunction = library.makeFunction(name: "fragment_main")
        
        guard let vertexFunction = vertexFunction,
              let mainFragmentFunction = mainFragmentFunction else {
            return nil
        }
        
        do {
            let pipeline = try createPipeline(vertexFunction: vertexFunction, fragmentFunction: mainFragmentFunction, pixelFormat: pixelFormat)
            mainPipeline = pipeline
            mainPipelinePixelFormat = pixelFormat
            return pipeline
        } catch {
            return nil
        }
    }
}
extension LiquidGlassRenderer: Equatable {
    static func == (lhs: LiquidGlassRenderer, rhs: LiquidGlassRenderer) -> Bool {
        return lhs === rhs
    }
}
