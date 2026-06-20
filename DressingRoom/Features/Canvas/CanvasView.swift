import SwiftUI
import PhotosUI

struct CanvasView: View {
    /// The CanvasViewModel is owned and persisted by MainTabView so it can be
    /// shared with GarmentExtractionView.  The view observes it automatically
    /// via @Observable without needing @StateObject or @ObservedObject.
    let viewModel: CanvasViewModel

    @State private var pickerItems: [PhotosPickerItem] = []

    var body: some View {
        ZStack {
            // Background — tap to deselect all items
            Color(uiColor: .systemGroupedBackground)
                .ignoresSafeArea()
                .onTapGesture { viewModel.deselectAll() }

            if viewModel.items.isEmpty {
                CanvasEmptyStateView()
            } else {
                ForEach(viewModel.items) { item in
                    CanvasItemView(
                        image: item.image,
                        transform: viewModel.displayTransform(for: item.id),
                        isSelected: viewModel.selectedID == item.id,
                        onTap: { viewModel.select(item.id) },
                        onDragChanged: { viewModel.onDragChanged(for: item.id, value: $0) },
                        onDragEnded:   { viewModel.onDragEnded(for: item.id, value: $0) },
                        onRotationChanged:      { viewModel.onRotationChanged(for: item.id, angle: $0) },
                        onRotationEnded:        { viewModel.onRotationEnded(for: item.id, angle: $0) },
                        onMagnificationChanged: { viewModel.onMagnificationChanged(for: item.id, factor: $0) },
                        onMagnificationEnded:   { viewModel.onMagnificationEnded(for: item.id, factor: $0) }
                    )
                    .zIndex(viewModel.selectedID == item.id ? 1 : 0)
                }
            }

            VStack {
                Spacer()
                CanvasControlBar(
                    pickerItems: $pickerItems,
                    hasSelection: viewModel.selectedID != nil,
                    onReset:  viewModel.resetSelected,
                    onDelete: viewModel.removeSelected
                )
                .padding(.bottom, 32)
            }
        }
        .onChange(of: pickerItems) { _, newItems in
            guard !newItems.isEmpty else { return }
            Task {
                for pickerItem in newItems {
                    guard let data = try? await pickerItem.loadTransferable(type: Data.self),
                          let uiImage = UIImage(data: data) else { continue }
                    viewModel.addImage(uiImage)
                }
                pickerItems = []
            }
        }
    }
}

#Preview {
    CanvasView(viewModel: CanvasViewModel())
}
