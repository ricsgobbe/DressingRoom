import SwiftUI

struct CanvasItem: Identifiable {
    let id: UUID
    var image: UIImage
    var transform: CanvasTransform

    init(image: UIImage) {
        self.id = UUID()
        self.image = image
        self.transform = .identity
    }
}
