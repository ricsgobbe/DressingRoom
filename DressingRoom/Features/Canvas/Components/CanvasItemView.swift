import SwiftUI

/// A single image item on the canvas.
/// Stateless — all transform values and interaction callbacks are injected.
struct CanvasItemView: View {
    let image: UIImage
    let transform: CanvasTransform
    let isSelected: Bool

    let onTap: () -> Void
    let onDragChanged: (DragGesture.Value) -> Void
    let onDragEnded: (DragGesture.Value) -> Void
    let onRotationChanged: (Angle) -> Void
    let onRotationEnded: (Angle) -> Void
    let onMagnificationChanged: (CGFloat) -> Void
    let onMagnificationEnded: (CGFloat) -> Void

    var body: some View {
        Image(uiImage: image)
            .resizable()
            .scaledToFit()
            .frame(width: 280)
            .overlay(selectionBorder)
            .shadow(
                color: .black.opacity(isSelected ? 0.28 : 0.10),
                radius: isSelected ? 14 : 4
            )
            .scaleEffect(transform.scale)
            .rotationEffect(transform.rotation)
            .offset(transform.offset)
            .onTapGesture(perform: onTap)
            .simultaneousGesture(combinedGesture)
    }

    // MARK: - Selection indicator

    @ViewBuilder
    private var selectionBorder: some View {
        if isSelected {
            RoundedRectangle(cornerRadius: 2)
                .strokeBorder(Color.accentColor, lineWidth: 2)
                .padding(-1)
        }
    }

    // MARK: - Combined gesture (drag + pinch + rotate run simultaneously)

    private var combinedGesture: some Gesture {
        SimultaneousGesture(
            SimultaneousGesture(
                DragGesture()
                    .onChanged(onDragChanged)
                    .onEnded(onDragEnded),
                MagnifyGesture()
                    .onChanged { onMagnificationChanged($0.magnification) }
                    .onEnded { onMagnificationEnded($0.magnification) }
            ),
            RotateGesture()
                .onChanged { onRotationChanged($0.rotation) }
                .onEnded { onRotationEnded($0.rotation) }
        )
    }
}
