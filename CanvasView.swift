import SwiftUI

struct CanvasView: View {

    @StateObject private var viewModel = CanvasViewModel()

    // MARK: - Image picker state
    @State private var showImagePicker = false
    @State private var selectedImage: UIImage? = nil

    var body: some View {
        ZStack {
            // Background
            Color(uiColor: .systemGroupedBackground)
                .ignoresSafeArea()

            if let image = selectedImage {
                imageCanvas(image: image)
            } else {
                emptyState
            }

            // Controls overlay
            VStack {
                Spacer()
                controlBar
                    .padding(.bottom, 32)
            }
        }
        .sheet(isPresented: $showImagePicker) {
            ImagePicker(image: $selectedImage)
                .ignoresSafeArea()
        }
    }

    // MARK: - Subviews

    private func imageCanvas(image: UIImage) -> some View {
        Image(uiImage: image)
            .resizable()
            .scaledToFit()
            .frame(width: 280)
            .offset(viewModel.currentOffset)
            .rotationEffect(viewModel.currentRotation)
            .scaleEffect(viewModel.currentScale)
            .gesture(dragGesture)
            .gesture(rotationGesture)
            .gesture(magnificationGesture)
            .shadow(radius: 8)
    }

    private var emptyState: some View {
        VStack(spacing: 16) {
            Image(systemName: "photo.on.rectangle.angled")
                .font(.system(size: 64))
                .foregroundStyle(.secondary)
            Text("Tap + to add an image")
                .font(.headline)
                .foregroundStyle(.secondary)
        }
    }

    private var controlBar: some View {
        HStack(spacing: 24) {
            Button(action: { showImagePicker = true }) {
                Label("Add Image", systemImage: "plus.circle.fill")
                    .font(.title3.bold())
            }
            .tint(.blue)

            if selectedImage != nil {
                Button(action: viewModel.reset) {
                    Label("Reset", systemImage: "arrow.counterclockwise.circle.fill")
                        .font(.title3.bold())
                }
                .tint(.orange)
            }
        }
        .padding(.horizontal, 28)
        .padding(.vertical, 16)
        .background(.regularMaterial, in: Capsule())
        .shadow(color: .black.opacity(0.12), radius: 12, y: 4)
    }

    // MARK: - Gestures

    private var dragGesture: some Gesture {
        DragGesture()
            .onChanged { viewModel.onDragChanged($0) }
            .onEnded { viewModel.onDragEnded($0) }
    }

    private var rotationGesture: some Gesture {
        RotationGesture()
            .onChanged { viewModel.onRotationChanged($0) }
            .onEnded { viewModel.onRotationEnded($0) }
    }

    private var magnificationGesture: some Gesture {
        MagnificationGesture()
            .onChanged { viewModel.onMagnificationChanged($0) }
            .onEnded { viewModel.onMagnificationEnded($0) }
    }
}

// MARK: - Image Picker

struct ImagePicker: UIViewControllerRepresentable {
    @Binding var image: UIImage?
    @Environment(\.dismiss) private var dismiss

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.delegate = context.coordinator
        picker.sourceType = .photoLibrary
        return picker
    }

    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}

    final class Coordinator: NSObject, UINavigationControllerDelegate, UIImagePickerControllerDelegate {
        let parent: ImagePicker
        init(_ parent: ImagePicker) { self.parent = parent }

        func imagePickerController(_ picker: UIImagePickerController,
                                   didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            parent.image = info[.originalImage] as? UIImage
            parent.dismiss()
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            parent.dismiss()
        }
    }
}

#Preview {
    CanvasView()
}
