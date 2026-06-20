import SwiftUI
import PhotosUI

struct CanvasControlBar: View {
    @Binding var pickerItems: [PhotosPickerItem]
    let hasSelection: Bool
    let onReset: () -> Void
    let onDelete: () -> Void

    var body: some View {
        HStack(spacing: 24) {
            PhotosPicker(
                selection: $pickerItems,
                maxSelectionCount: 10,
                matching: .images
            ) {
                Label("Add", systemImage: "plus.circle.fill")
                    .font(.title3.bold())
            }
            .tint(.blue)

            if hasSelection {
                Button(action: onReset) {
                    Label("Reset", systemImage: "arrow.counterclockwise.circle.fill")
                        .font(.title3.bold())
                }
                .tint(.orange)

                Button(role: .destructive, action: onDelete) {
                    Label("Delete", systemImage: "trash.circle.fill")
                        .font(.title3.bold())
                }
            }
        }
        .padding(.horizontal, 28)
        .padding(.vertical, 16)
        .background(.regularMaterial, in: Capsule())
        .shadow(color: .black.opacity(0.12), radius: 12, y: 4)
    }
}
