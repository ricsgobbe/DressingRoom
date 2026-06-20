import SwiftUI

struct MainTabView: View {
    /// Single CanvasViewModel shared between the Canvas tab and the Extraction
    /// tab so that "Add to Canvas" in the Extraction flow directly populates
    /// the live canvas without any inter-feature messaging.
    @State private var canvasViewModel = CanvasViewModel()
    @State private var selectedTab: Tab = .canvas

    enum Tab { case canvas, extract, wardrobe, settings }

    var body: some View {
        TabView(selection: $selectedTab) {

            CanvasView(viewModel: canvasViewModel)
                .tabItem { Label("Canvas",  systemImage: "rectangle.and.pencil.and.ellipsis") }
                .tag(Tab.canvas)

            GarmentExtractionView { extractedImage in
                // Forwarded on the main actor — safe to mutate canvasViewModel here.
                canvasViewModel.addImage(extractedImage)
                selectedTab = .canvas
            }
            .tabItem { Label("Extract", systemImage: "scissors") }
            .tag(Tab.extract)

            WardrobeView()
                .tabItem { Label("Wardrobe", systemImage: "tshirt") }
                .tag(Tab.wardrobe)

            SettingsView()
                .tabItem { Label("Settings", systemImage: "gearshape") }
                .tag(Tab.settings)
        }
    }
}

#Preview {
    MainTabView()
}
