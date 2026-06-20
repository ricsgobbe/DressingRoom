import SwiftUI
import Combine

@MainActor
final class CanvasViewModel: ObservableObject {

    // MARK: - Persisted state (committed after gesture ends)
    @Published var offset: CGSize = .zero
    @Published var rotation: Angle = .zero
    @Published var scale: CGFloat = 1.0

    // MARK: - Live gesture deltas (applied on top of persisted state)
    @Published var dragDelta: CGSize = .zero
    @Published var rotationDelta: Angle = .zero
    @Published var scaleDelta: CGFloat = 1.0

    // MARK: - Computed current transform values
    var currentOffset: CGSize {
        CGSize(
            width: offset.width + dragDelta.width,
            height: offset.height + dragDelta.height
        )
    }

    var currentRotation: Angle { rotation + rotationDelta }
    var currentScale: CGFloat { scale * scaleDelta }

    // MARK: - Gesture handlers

    func onDragChanged(_ value: DragGesture.Value) {
        dragDelta = value.translation
    }

    func onDragEnded(_ value: DragGesture.Value) {
        offset = CGSize(
            width: offset.width + value.translation.width,
            height: offset.height + value.translation.height
        )
        dragDelta = .zero
    }

    func onRotationChanged(_ angle: Angle) {
        rotationDelta = angle
    }

    func onRotationEnded(_ angle: Angle) {
        rotation += angle
        rotationDelta = .zero
    }

    func onMagnificationChanged(_ scale: CGFloat) {
        scaleDelta = scale
    }

    func onMagnificationEnded(_ scale: CGFloat) {
        self.scale *= scale
        scaleDelta = 1.0
    }

    // MARK: - Reset

    func reset() {
        withAnimation(.spring(response: 0.4, dampingFraction: 0.7)) {
            offset = .zero
            rotation = .zero
            scale = 1.0
            dragDelta = .zero
            rotationDelta = .zero
            scaleDelta = 1.0
        }
    }
}
