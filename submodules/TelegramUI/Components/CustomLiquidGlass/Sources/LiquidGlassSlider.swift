import UIKit

public class LiquidGlassSlider: UIView {
    
    public var value: Double = 50.0 {
        didSet {
            updateSlider()
        }
    }
    
    public var range: ClosedRange<Double> = 0...100 {
        didSet {
            updateSlider()
        }
    }
    
    public var onValueChanged: ((Double) -> Void)?
    
    private var isTapped: Bool = false {
        didSet {
            updateHandleAppearance()
        }
    }
    
    private var dragStartValue: Double = 0.0
    private var isDragging: Bool = false
    private var panGestureStarted: Bool = false
    private var previousValue: Double = -1
    private var glassAnimator: UIViewPropertyAnimator?
    
    private var pendingValue: Double?
    private var isRendering: Bool = false
    private var lastRenderedValue: Double = 50.0
    private var renderStartTime: CFTimeInterval = 0
    private var isViewHierarchyReady: Bool = false
    private var hasAppeared: Bool = false
        
    private let handleWidth: CGFloat = 38
    private let glassHandleWidth: CGFloat = 40
    private let handleHeight: CGFloat = 24
    private static let overlayPadding: CGFloat = 60
    private let handleOverlayWidth: CGFloat = 60 + overlayPadding
    private let handleOverlayHeight: CGFloat = 44 + overlayPadding
    private let trackHeight: CGFloat = 6
    private let trackCornerRadius: CGFloat = 3
        
    private let trackLayer = CALayer()
    private let filledLayer = CALayer()
    private let handleLayer = CALayer()
        
    private var handleGlassView: LiquidGlassHandleView?
        
    override init(frame: CGRect) {
        super.init(frame: frame)
        setupSlider()
    }
    
    required init?(coder: NSCoder) {
        super.init(coder: coder)
        setupSlider()
    }
        
    private func setupSlider() {
        backgroundColor = .clear
        
        trackLayer.backgroundColor = UIColor.gray.withAlphaComponent(0.2).cgColor
        trackLayer.cornerRadius = trackCornerRadius
        layer.addSublayer(trackLayer)
        
        filledLayer.backgroundColor = UIColor.systemBlue.cgColor
        filledLayer.cornerRadius = trackCornerRadius
        layer.addSublayer(filledLayer)
        
        handleLayer.backgroundColor = UIColor.white.cgColor
        handleLayer.cornerRadius = handleHeight / 2
        handleLayer.shadowColor = UIColor.black.cgColor
        handleLayer.shadowOpacity = 0.1
        handleLayer.shadowOffset = CGSize(width: 0, height: 2)
        handleLayer.shadowRadius = 4
        layer.addSublayer(handleLayer)
                
        let metalView = LiquidGlassHandleView(frame: calculateHandleOverlayFrame(withHandleOffset: 0))
        metalView.backgroundColor = .clear
        metalView.isOpaque = false
        metalView.isUserInteractionEnabled = false
        metalView.isHidden = true
        let maskLayer = CAShapeLayer()
        let maskRect = CGRect(x: 27, y: 25, width: 66, height: 54)
        maskLayer.path = UIBezierPath(rect: maskRect).cgPath
        metalView.layer.mask = maskLayer
        
        addSubview(metalView)
        self.handleGlassView = metalView
        
        let panGesture = UIPanGestureRecognizer(target: self, action: #selector(handlePan(_:)))
        panGesture.minimumNumberOfTouches = 1
        panGesture.maximumNumberOfTouches = 1
        addGestureRecognizer(panGesture)
        
        lastRenderedValue = value
        
        checkViewHierarchyReady()
    }
    
    public override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil {
            isViewHierarchyReady = false
            handleGlassView?.stopDisplayLink()
        } else {
            checkViewHierarchyReady()
        }
    }
    
    public override func didMoveToSuperview() {
        super.didMoveToSuperview()
        if superview == nil {
            isViewHierarchyReady = false
            handleGlassView?.stopDisplayLink()
        } else {
            checkViewHierarchyReady()
        }
    }
    
    private func checkViewHierarchyReady() {
        guard !isViewHierarchyReady else { return }
        
        guard window != nil,
              superview != nil,
              !isHidden,
              alpha > 0,
              bounds.width > 0,
              bounds.height > 0 else {
            return
        }
        
        DispatchQueue.main.async { [weak self] in
            self?.ensureViewHierarchyReady()
        }
    }
    
    private func ensureViewHierarchyReady() {
        guard !isViewHierarchyReady else { return }
        
        guard window != nil,
              superview != nil,
              !isHidden,
              alpha > 0,
              bounds.width > 0,
              bounds.height > 0 else {
            return
        }
        
        isViewHierarchyReady = true
        
        if let metalView = handleGlassView {
            metalView.captureBackgroundContent()
            setupRenderCallback()
            updateSlider()
        }
    }
        
    public override func layoutSubviews() {
        super.layoutSubviews()
        
        if !isViewHierarchyReady {
            checkViewHierarchyReady()
        }
        
        if !isTapped && isViewHierarchyReady {
            updateSlider()
        }
    }
    
    private func setupRenderCallback() {
        guard let renderer = handleGlassView?.metalRenderer else {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in
                self?.setupRenderCallback()
            }
            return
        }
        
        renderer.onRenderComplete = { [weak self] in
            guard let self = self else { return }
            self.isRendering = false
            self.renderStartTime = 0
            
            self.onValueChanged?(self.lastRenderedValue)
            
            if let pendingValue = self.pendingValue {
                self.pendingValue = nil
                self.value = pendingValue
            }
        }
    }
    
    private func updateSlider() {
        guard isViewHierarchyReady,
              bounds.width > 0 && bounds.height > 0,
              window != nil,
              !isHidden,
              alpha > 0 else { return }
        if previousValue == value { return }
        
        let normalizedValue = (value - range.lowerBound) / (range.upperBound - range.lowerBound)
        let handleOffset = (bounds.width - handleWidth) * CGFloat(normalizedValue)
        updateSliderVisuals(handleOffset: handleOffset)
        
        let currentTime = CACurrentMediaTime()
        if isRendering {
            if renderStartTime > 0 && currentTime - renderStartTime > 0.1 {
                isRendering = false
                renderStartTime = 0
            } else {
                pendingValue = value
                previousValue = value
                return
            }
        }
        
        if let renderer = handleGlassView?.metalRenderer, renderer.onRenderComplete != nil {
            isRendering = true
            renderStartTime = currentTime
            lastRenderedValue = value
        } else {
            onValueChanged?(value)
        }
        
        previousValue = value
    }
    
    private func updateSliderVisuals(handleOffset: CGFloat) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        
        trackLayer.frame = CGRect(
            x: 0,
            y: (bounds.height - trackHeight) / 2,
            width: bounds.width,
            height: trackHeight
        )
        
        let halfGlassHandleWidth = glassHandleWidth / 2
        let handleCenter = handleOffset + halfGlassHandleWidth
        
        let maxHandleOffset = bounds.width - handleWidth
        let filledWidth: CGFloat
        
        let halfDifference = (glassHandleWidth - handleWidth) / 2
        let handleRightEdge = handleOffset + handleWidth
        
        if handleOffset <= halfDifference {
            let progress = handleOffset / halfDifference
            filledWidth = halfGlassHandleWidth * progress
        }
        else if handleRightEdge < bounds.width - halfGlassHandleWidth {
            filledWidth = handleCenter
        } else {
            if handleOffset >= maxHandleOffset {
                filledWidth = bounds.width
            } else {
                let accelerationStartRightEdge = bounds.width - halfGlassHandleWidth
                let accelerationStartCenter = accelerationStartRightEdge - handleWidth + halfGlassHandleWidth
                
                let distanceFromAccelerationStart = handleRightEdge - accelerationStartRightEdge
                let accelerationRange = halfGlassHandleWidth
                let progress = min(1.0, distanceFromAccelerationStart / accelerationRange)
                
                let distanceToEnd = bounds.width - accelerationStartCenter
                filledWidth = accelerationStartCenter + (distanceToEnd * progress)
            }
        }
        
        filledLayer.isHidden = filledWidth <= 0
        filledLayer.frame = CGRect(
            x: 0,
            y: (bounds.height - trackHeight) / 2,
            width: max(0, min(filledWidth, bounds.width)),
            height: trackHeight
        )
        
        handleLayer.frame = CGRect(
            x: handleOffset,
            y: (bounds.height - handleHeight) / 2,
            width: handleWidth,
            height: handleHeight
        )
        
        if let metalView = handleGlassView {
            let overlayFrame = calculateHandleOverlayFrame(withHandleOffset: handleOffset)
            metalView.frame = overlayFrame
            metalView.setNeedsLayout()
            metalView.layoutIfNeeded()
        }
        
        trackLayer.setNeedsDisplay()
        filledLayer.setNeedsDisplay()
        handleLayer.setNeedsDisplay()
        
        handleGlassView?.captureBackgroundContent()
        CATransaction.commit()
    }
    
    private func calculateHandleOverlayFrame(withHandleOffset handleOffset: CGFloat) -> CGRect {
        CGRect(
            x: handleOffset + (handleWidth - handleOverlayWidth) / 2,
            y: (bounds.height - handleOverlayHeight) / 2,
            width: handleOverlayWidth,
            height: handleOverlayHeight
        )
    }
        
    private func updateHandleAppearance() {
        let isOverlayHidden = !(isTapped || isDragging)
        
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        handleLayer.opacity = !isOverlayHidden ? 0 : 1
        CATransaction.commit()
        
        guard let glassView = handleGlassView else { return }
        
        glassAnimator?.stopAnimation(true)
        glassAnimator?.finishAnimation(at: .current)
        glassAnimator = nil
        
        if isOverlayHidden {
            glassAnimator = UIViewPropertyAnimator(duration: 0.2, curve: .easeOut) {
                glassView.alpha = 0
            }
            glassAnimator?.addCompletion { _ in
                glassView.isHidden = true
                glassView.stopDisplayLink()
            }
            glassAnimator?.startAnimation()
        } else {
            if let renderer = glassView.metalRenderer {
                if renderer.onRenderComplete == nil {
                    renderer.onRenderComplete = { [weak self] in
                        guard let self = self else { return }
                        self.isRendering = false
                        self.renderStartTime = 0
                        
                        self.onValueChanged?(self.lastRenderedValue)
                        
                        if let pendingValue = self.pendingValue {
                            self.pendingValue = nil
                            self.value = pendingValue
                        }
                    }
                }
                
                let resolution = renderer.parameters.resolutionPixels
                if resolution.x > 0 && resolution.y > 0 {
                    let centerX = resolution.x * 0.5
                    let centerY = resolution.y * 0.5
                    renderer.parameters.mouse = SIMD2<Float>(centerX, centerY)
                    renderer.parameters.mouseSpring = SIMD2<Float>(centerX, centerY)
                }
            }
            
            guard isViewHierarchyReady,
                  window != nil,
                  superview != nil,
                  !isHidden,
                  alpha > 0,
                  bounds.width > 0,
                  bounds.height > 0 else {
                return
            }
            
            glassView.captureBackgroundContent()
            
            glassView.alpha = 0
            glassView.isHidden = false
            
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.01) {
                guard self.isViewHierarchyReady,
                      self.window != nil,
                      !self.isHidden else {
                    return
                }
                
                glassView.startDisplayLink()
                
                self.glassAnimator = UIViewPropertyAnimator(duration: 0.2, curve: .easeOut) {
                    glassView.alpha = 1
                }
                self.glassAnimator?.startAnimation()
            }
        }
    }
    
    private func isTouchOnHandle(_ location: CGPoint) -> Bool {
        let normalizedValue = (value - range.lowerBound) / (range.upperBound - range.lowerBound)
        let handleOffset = (bounds.width - handleWidth) * CGFloat(normalizedValue)
        let handleFrame = CGRect(
            x: handleOffset,
            y: (bounds.height - handleHeight) / 2,
            width: handleWidth,
            height: handleHeight
        )
        return handleFrame.contains(location)
    }
        
    @objc private func handlePan(_ gesture: UIPanGestureRecognizer) {
        let location = gesture.location(in: self)
        let translation = gesture.translation(in: self)
        
        switch gesture.state {
        case .began:
            panGestureStarted = true
            if isTouchOnHandle(location) {
                isTapped = true
            }
            isDragging = true
            dragStartValue = value
            
        case .changed:
            let translationMagnitude = sqrt(pow(translation.x, 2) + pow(translation.y, 2))
            if translationMagnitude > 1.0 {
                let availableWidth = bounds.width - handleWidth
                let deltaX = translation.x
                let deltaValue = (deltaX / availableWidth) * (range.upperBound - range.lowerBound)
                let newValue = dragStartValue + deltaValue
                value = min(max(range.lowerBound, newValue), range.upperBound)
            }
            
        case .ended, .cancelled:
            isDragging = false
            panGestureStarted = false
            isTapped = false
            dragStartValue = 0.0
            
        default:
            break
        }
    }
        
    public override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        super.touchesBegan(touches, with: event)
        panGestureStarted = false
        guard let touch = touches.first else { return }
        let location = touch.location(in: self)
        if isTouchOnHandle(location) {
            isTapped = true
        }
    }
    
    public override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        super.touchesEnded(touches, with: event)
        if !panGestureStarted {
            isTapped = false
        }
    }
    
    public override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        super.touchesCancelled(touches, with: event)
        isTapped = false
        isDragging = false
        panGestureStarted = false
    }
        
    public override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let expandedBounds = bounds.insetBy(dx: -20, dy: -20)
        if expandedBounds.contains(point) {
            return self
        }
        return super.hitTest(point, with: event)
    }
}
