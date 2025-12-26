import UIKit
import simd

class LiquidGlassHandleView: LiquidGlassBaseView {
    override init(frame: CGRect) {
        super.init(frame: frame)
        configureHandle()
        initializeMetal(withFrame: frame)
    }
    
    required init?(coder: NSCoder) {
        super.init(coder: coder)
        configureHandle()
        initializeMetal(withFrame: frame)
    }
    
    private func configureHandle() {
        configureParameters = { (params: inout LiquidGlassRendererParameters) in
            
            params.mouse = SIMD2<Float>(0, 0)
            params.mouseSpring = SIMD2<Float>(0, 0)
            
            params.shapeWidthPoints = 56
            params.shapeHeightPoints = 38
            params.shapeRadius = 23
            params.shapeRoundness = 2.56
            
            params.refThickness = 20
            params.refFactor = 1.4
            params.refDispersion = 7
            params.refFresnelRange = 30
            params.refFresnelHardness = 20
            params.refFresnelFactor = 20
            
            params.glareRange = 30
            params.glareHardness = 20
            params.glareFactor = 20
            params.glareConvergence = 50
            params.glareOppositeFactor = 80
            params.glareAngle = -45
            
            params.blurRadius = 1
            params.blurEdge = true
            
            params.tint = SIMD4<Float>(1, 1, 1, 0)
            
            params.shadowExpand = 2
            params.shadowFactor = 10
            params.shadowPosition = SIMD2<Float>(0, 0)
            
            params.computeBlurWeights()
        }
    }
}
