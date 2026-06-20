import SwiftUI

struct WardrobeView: View {
    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                Image(systemName: "tshirt")
                    .font(.system(size: 64))
                    .foregroundStyle(.secondary)
                Text("Your wardrobe is empty")
                    .foregroundStyle(.secondary)
            }
            .navigationTitle("Wardrobe")
        }
    }
}

#Preview {
    WardrobeView()
}
