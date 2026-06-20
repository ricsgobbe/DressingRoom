import SwiftUI

struct CanvasEmptyStateView: View {
    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "photo.on.rectangle.angled")
                .font(.system(size: 64))
                .foregroundStyle(.secondary)
            Text("Tap + to add an image")
                .font(.headline)
                .foregroundStyle(.secondary)
        }
    }
}

#Preview {
    CanvasEmptyStateView()
}
