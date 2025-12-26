import UIKit

class LiquidGlassUtilities {
    static func dpr() -> Float {
        Float(scale())
    }
    
    static func scale() -> CGFloat {
        if #available(iOS 13.0, *) {
            return UITraitCollection.current.displayScale
        } else {
            return UIScreen.main.scale
        }
    }
    
    static func keyWidow() -> UIWindow? {
        if #available(iOS 13, *) {
            return UIApplication.shared.connectedScenes
                .compactMap { $0 as? UIWindowScene }
                .flatMap { $0.windows }
                .first { $0.isKeyWindow }
        } else {
            return UIApplication.shared.keyWindow
        }
    }
}
