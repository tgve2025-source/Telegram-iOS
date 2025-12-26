import Foundation

struct LiquidGlassRendererParameters: Equatable {
    var resolutionPixels: SIMD2<Float> = SIMD2<Float>(10, 10)
    lazy var dpr: Float = {
        LiquidGlassUtilities.dpr()
    }()
    
    var shaderViewWidthPoints: Float = 400
    var shaderViewHeightPoints: Float = 400
    
    var mouse: SIMD2<Float> = SIMD2<Float>(0, 0)
    var mouseSpring: SIMD2<Float> = SIMD2<Float>(0, 0)
    
    var shapeWidthPoints: Float = 103
    var shapeHeightPoints: Float = 71
    var shapeRadius: Float = 100
    var shapeRoundness: Float = 5
    var mergeRate: Float = 0.05
    var showShape1: Bool = false
    
    var bgType: Int = 0
    var bgTextureRatio: Float = 1.0
    var bgTextureReady: Bool = false
    var bgTextureScrollOffset: SIMD2<Float> = SIMD2<Float>(0, 0)
    
    var shadowExpand: Float = 10
    var shadowFactor: Float = 3.6
    var shadowPosition: SIMD2<Float> = SIMD2<Float>(-1.6, -5.3)
    
    var refThickness: Float = 49
    var refFactor: Float = 2.41
    var refDispersion: Float = 7
    var refFresnelRange: Float = 30
    var refFresnelFactor: Float = 20
    var refFresnelHardness: Float = 20
    
    var glareRange: Float = 30
    var glareHardness: Float = 20
    var glareFactor: Float = 90
    var glareConvergence: Float = 50
    var glareOppositeFactor: Float = 80
    var glareAngle: Float = -45
    
    var blurRadius: Int = 1 {
        didSet {
            computeBlurWeights()
        }
    }
    lazy var blurWeights: [Float] = []
    var blurEdge: Bool = true
    
    var tint: SIMD4<Float> = SIMD4<Float>(1, 1, 1, 0)
    
    var springSizeFactor: Float = 10
    
    var step: Int = 9
    
    mutating func computeBlurWeights() {
        let sigma = Float(blurRadius) / 3.0
        var kernel: [Float] = []
        var sum: Float = 0
        
        for i in 0...blurRadius {
            let weight = exp(-0.5 * Float(i * i) / (sigma * sigma))
            kernel.append(weight)
            sum += i == 0 ? weight : weight * 2
        }
        
        blurWeights = kernel.map { $0 / sum }
    }
}
