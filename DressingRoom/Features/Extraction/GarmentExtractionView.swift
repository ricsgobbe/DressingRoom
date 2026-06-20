import SwiftUI
import PhotosUI

/// Root view for the garment extraction feature.
/// Drives the state machine exposed by GarmentExtractionViewModel and hands
/// the finished transparent UIImage back to the caller via `onAddToCanvas`.
struct GarmentExtractionView: View {

    @State private var viewModel = GarmentExtractionViewModel()
    @State private var pickerItem: PhotosPickerItem?

    /// Called when the user taps "Add to Canvas".  The parent (MainTabView)
    /// forwards the UIImage to the shared CanvasViewModel and switches tabs.
    let onAddToCanvas: (UIImage) -> Void

    var body: some View {
        NavigationStack {
            Group {
                switch viewModel.state {
                case .idle:
                    idleView
                case .processing:
                    ProcessingStateView()
                case .success(let result):
                    ExtractionResultView(result: result) {
                        onAddToCanvas(result.extractedImage)
                    }
                case .failure(let error):
                    errorView(error)
                }
            }
            .navigationTitle("Extract")
            .toolbar { toolbar }
            .animation(.default, value: toolbarIsVisible)
        }
        .onChange(of: pickerItem) { _, newItem in
            Task {
                guard let data = try? await newItem?.loadTransferable(type: Data.self),
                      let image = UIImage(data: data) else { return }
                await viewModel.process(image: image)
            }
        }
    }

    // MARK: - Sub-views

    private var idleView: some View {
        VStack(spacing: 20) {
            Spacer()
            Image(systemName: "scissors.circle")
                .font(.system(size: 72))
                .foregroundStyle(.secondary)
            Text("Extract a Garment")
                .font(.title2.bold())
            Text("Select a photo to isolate the clothing item\nfrom its background.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
            Spacer()
            pickerButton(label: "Choose Photo", icon: "photo.on.rectangle")
                .padding(.bottom, 40)
        }
        .padding()
    }

    private func errorView(_ error: ProcessingError) -> some View {
        VStack(spacing: 16) {
            Spacer()
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 56))
                .foregroundStyle(.orange)
            Text("Could Not Extract Garment")
                .font(.title3.bold())
            Text(error.errorDescription ?? "An unexpected error occurred.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
                .padding(.horizontal)
            Spacer()
            pickerButton(label: "Try Another Photo", icon: "photo.on.rectangle")
            Button("Dismiss") { viewModel.reset() }
                .foregroundStyle(.secondary)
                .padding(.bottom, 40)
        }
        .padding()
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        if toolbarIsVisible {
            ToolbarItem(placement: .topBarTrailing) {
                PhotosPicker(selection: $pickerItem, matching: .images) {
                    Image(systemName: "photo.badge.plus")
                }
            }
        }
    }

    /// Only show the toolbar picker button when a result is already displayed.
    private var toolbarIsVisible: Bool {
        if case .success = viewModel.state { return true }
        return false
    }

    private func pickerButton(label: String, icon: String) -> some View {
        PhotosPicker(selection: $pickerItem, matching: .images) {
            Label(label, systemImage: icon)
                .font(.headline)
                .padding(.horizontal, 24)
                .padding(.vertical, 12)
                .background(Color.accentColor, in: Capsule())
                .foregroundStyle(.white)
        }
    }
}
