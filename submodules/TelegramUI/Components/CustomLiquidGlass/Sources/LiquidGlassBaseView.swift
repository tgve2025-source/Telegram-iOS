import UIKit
import MetalKit
import simd

public class LiquidGlassBaseView: UIView {
    private var mtkView: MTKView!
    private var renderer: LiquidGlassRenderer?
    private var coordinator: Coordinator!
    private var displayLink: CADisplayLink?
    private var previousWidth: CGFloat = 0
    private var previousHeight: CGFloat = 0
    
    var configureParameters: ((inout LiquidGlassRendererParameters) -> Void)?
    var correctShapeParameters: ((inout LiquidGlassRendererParameters) -> Void)?
    var onBackgroundUpdate: (() -> Void)?
    
    override init(frame: CGRect) {
        super.init(frame: frame)
    }
    
    required init?(coder: NSCoder) {
        super.init(coder: coder)
    }
    
    deinit {
        stopDisplayLink()
    }
    
    func initializeMetal(withFrame: CGRect) {
        setupMetal(withFrame: withFrame)
    }
    
    private func setupMetal(withFrame frame: CGRect) {
        guard let device = MTLCreateSystemDefaultDevice() else {
            return
        }
        
        mtkView = MTKView(frame: frame, device: device)
        mtkView.preferredFramesPerSecond = 60
        mtkView.enableSetNeedsDisplay = false
        mtkView.isPaused = false
        mtkView.clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        mtkView.framebufferOnly = false
        mtkView.translatesAutoresizingMaskIntoConstraints = false
        mtkView.isUserInteractionEnabled = false // Allow gestures to pass through to parent
        addSubview(mtkView)
        
        NSLayoutConstraint.activate([
            mtkView.topAnchor.constraint(equalTo: topAnchor),
            mtkView.leadingAnchor.constraint(equalTo: leadingAnchor),
            mtkView.trailingAnchor.constraint(equalTo: trailingAnchor),
            mtkView.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])
        
        do {
            renderer = try LiquidGlassRenderer(device: device)
            
            if let configureParameters = configureParameters {
                configureParameters(&renderer!.parameters)
            }

            let dpr = LiquidGlassUtilities.dpr()
            let resolution = SIMD2<Float>(Float(frame.size.width) * dpr, Float(frame.size.height) * dpr)
            renderer?.parameters.resolutionPixels = resolution
            renderer?.resize(widthPixels: Int(Float(frame.size.width) * dpr), heightPixels: Int(Float(frame.size.height) * dpr))
            
            if resolution.x > 0 && resolution.y > 0 {
                let centerX = resolution.x * 0.5
                let centerY = resolution.y * 0.5
                renderer?.parameters.mouse = SIMD2<Float>(centerX, centerY)
                renderer?.parameters.mouseSpring = SIMD2<Float>(centerX, centerY)
            }
            
            coordinator = Coordinator()
            coordinator.renderer = renderer
            mtkView.delegate = coordinator
        } catch {
        }
    }
    
    public func resize(width: CGFloat, height: CGFloat) {
        if isNewSize(width: width, height: height) {
            previousWidth = width
            previousHeight = height
            let dpr = LiquidGlassUtilities.dpr()
            let widthInPixels = Int(width * CGFloat(dpr))
            let heightInPixels = Int(height * CGFloat(dpr))
            
            renderer?.parameters.shapeWidthPoints = Float(width)
            renderer?.parameters.shapeHeightPoints = Float(height)
            correctShapeParameters?(&renderer!.parameters)
            
            renderer?.resize(widthPixels: widthInPixels, heightPixels: heightInPixels)
        }
    }
    
    private func isNewSize(width: CGFloat, height: CGFloat) -> Bool {
        return previousWidth != width || previousHeight != height
    }
    
    func loadBackgroundImage(_ image: UIImage) {
        renderer?.loadBackgroundImage(image: image)
        renderer?.parameters.bgType = 7
        renderer?.parameters.bgTextureReady = true
    }
    
    var parameters: LiquidGlassRendererParameters? {
        return renderer?.parameters
    }
    
    var metalRenderer: LiquidGlassRenderer? {
        return renderer
    }
    
    public override func layoutSubviews() {
        super.layoutSubviews()
        
        let newWidth = bounds.width
        let newHeight = bounds.height
        if isNewSize(width: newWidth, height: newHeight) {
            if let renderer = renderer {
                previousWidth = newWidth
                previousHeight = newHeight
                let dpr = LiquidGlassUtilities.dpr()
                let widthInPixels = Int(bounds.width * CGFloat(dpr))
                let heightInPixels = Int(bounds.height * CGFloat(dpr))
                renderer.resize(widthPixels: widthInPixels, heightPixels: heightInPixels)
            }
        }
    }
        
    public func startDisplayLink() {
        guard displayLink == nil else { return }
        
        displayLink = CADisplayLink(target: self, selector: #selector(updateBackground))
        displayLink?.preferredFramesPerSecond = 60 // Match Metal rendering rate
        displayLink?.add(to: .main, forMode: .common)
    }
    
    public func stopDisplayLink() {
        displayLink?.invalidate()
        displayLink = nil
    }
    
    @objc private func updateBackground() {
        onBackgroundUpdate?()
        captureBackgroundContent()
    }
        
    func captureBackgroundContent() {
        guard window != nil,
              superview != nil,
              !isHidden,
              alpha > 0,
              bounds.width > 0,
              bounds.height > 0 else {
            return
        }
        
        let contentSize = CGSize(width: self.bounds.size.width, height: self.bounds.size.height)
        UIGraphicsBeginImageContextWithOptions(contentSize, false, LiquidGlassUtilities.scale())
        defer { UIGraphicsEndImageContext() }
                        
        guard let keyWindow = LiquidGlassUtilities.keyWidow() else { return }
        let originInKeyWindow = self.convert(self.bounds.origin, to: keyWindow)
        
        guard let context = UIGraphicsGetCurrentContext() else { return }
        context.translateBy(x: -originInKeyWindow.x, y: -originInKeyWindow.y)
        
        keyWindow.layer.render(in: context)
        
        guard let snapshot = UIGraphicsGetImageFromCurrentImageContext() else { return }
        self.loadBackgroundImage(snapshot)
    }
        
    class Coordinator: NSObject, MTKViewDelegate {
        var renderer: LiquidGlassRenderer?
        
        func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {
            renderer?.resize(widthPixels: Int(size.width), heightPixels: Int(size.height))
        }
        
        func draw(in view: MTKView) {
            guard let renderer = renderer,
                  let drawable = view.currentDrawable else {
                return
            }
            
            if renderer.parameters.blurWeights.isEmpty {
                renderer.parameters.computeBlurWeights()
            }
            
            let currentMouse = renderer.parameters.mouse
            let currentSpring = renderer.parameters.mouseSpring
            let springFactor: Float = 0.2
            let newSpring = SIMD2<Float>(
                currentSpring.x + (currentMouse.x - currentSpring.x) * springFactor,
                currentSpring.y + (currentMouse.y - currentSpring.y) * springFactor
            )
            renderer.parameters.mouseSpring = newSpring
            
            renderer.render(to: drawable)
        }
    }
}
