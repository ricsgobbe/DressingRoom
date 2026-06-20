import SwiftUI

@Observable
final class CanvasViewModel {

    // MARK: - Canvas items in z-order (last = topmost)
    private(set) var items: [CanvasItem] = []

    // MARK: - Selection
    private(set) var selectedID: UUID?

    // MARK: - In-flight gesture deltas (applied on top of the selected item's committed transform)
    private var dragDelta: CGSize = .zero
    private var rotationDelta: Angle = .zero
    private var scaleDelta: CGFloat = 1.0

    // MARK: - Computed transform for display

    /// Returns the committed transform for a given item, plus in-flight deltas if it is selected.
    func displayTransform(for id: UUID) -> CanvasTransform {
        guard let item = items.first(where: { $0.id == id }) else { return .identity }
        guard id == selectedID else { return item.transform }
        return CanvasTransform(
            offset: CGSize(
                width: item.transform.offset.width + dragDelta.width,
                height: item.transform.offset.height + dragDelta.height
            ),
            rotation: item.transform.rotation + rotationDelta,
            scale: item.transform.scale * scaleDelta
        )
    }

    // MARK: - Item management

    func addImage(_ image: UIImage) {
        let item = CanvasItem(image: image)
        items.append(item)
        select(item.id)
    }

    func select(_ id: UUID) {
        commitDeltas()
        selectedID = id
    }

    func deselectAll() {
        commitDeltas()
        selectedID = nil
    }

    func removeSelected() {
        guard let id = selectedID else { return }
        clearDeltas()
        items.removeAll { $0.id == id }
        selectedID = items.last?.id
    }

    func resetSelected() {
        guard let id = selectedID,
              let idx = items.firstIndex(where: { $0.id == id }) else { return }
        withAnimation(.spring(response: 0.4, dampingFraction: 0.7)) {
            items[idx].transform = .identity
            clearDeltas()
        }
    }

    // MARK: - Gesture handlers (only act when the item is the current selection)

    func onDragChanged(for id: UUID, value: DragGesture.Value) {
        guard id == selectedID else { return }
        dragDelta = value.translation
    }

    func onDragEnded(for id: UUID, value: DragGesture.Value) {
        guard id == selectedID,
              let idx = items.firstIndex(where: { $0.id == id }) else { return }
        items[idx].transform.offset = CGSize(
            width: items[idx].transform.offset.width + value.translation.width,
            height: items[idx].transform.offset.height + value.translation.height
        )
        dragDelta = .zero
    }

    func onRotationChanged(for id: UUID, angle: Angle) {
        guard id == selectedID else { return }
        rotationDelta = angle
    }

    func onRotationEnded(for id: UUID, angle: Angle) {
        guard id == selectedID,
              let idx = items.firstIndex(where: { $0.id == id }) else { return }
        items[idx].transform.rotation += angle
        rotationDelta = .zero
    }

    func onMagnificationChanged(for id: UUID, factor: CGFloat) {
        guard id == selectedID else { return }
        scaleDelta = factor
    }

    func onMagnificationEnded(for id: UUID, factor: CGFloat) {
        guard id == selectedID,
              let idx = items.firstIndex(where: { $0.id == id }) else { return }
        items[idx].transform.scale *= factor
        scaleDelta = 1.0
    }

    // MARK: - Private helpers

    /// Flush in-flight deltas into the selected item's committed transform.
    private func commitDeltas() {
        guard let id = selectedID,
              let idx = items.firstIndex(where: { $0.id == id }) else {
            clearDeltas()
            return
        }
        items[idx].transform.offset = CGSize(
            width: items[idx].transform.offset.width + dragDelta.width,
            height: items[idx].transform.offset.height + dragDelta.height
        )
        items[idx].transform.rotation += rotationDelta
        items[idx].transform.scale *= scaleDelta
        clearDeltas()
    }

    private func clearDeltas() {
        dragDelta = .zero
        rotationDelta = .zero
        scaleDelta = 1.0
    }
}
