import SwiftUI

struct CanvasTransform {
    var offset: CGSize = .zero
    var rotation: Angle = .zero
    var scale: CGFloat = 1.0

    static let identity = CanvasTransform()
}
