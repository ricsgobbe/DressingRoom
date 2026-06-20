import SwiftUI

/// Displays the three pipeline outputs and provides two actions:
///   • Save to Photos — writes the transparent PNG to the camera roll.
///   • Add to Canvas  — passes the UIImage to the shared CanvasViewModel.
struct ExtractionResultView: View {
    let result: SegmentationResult
    let onAddToCanvas: () -> Void

    // MARK: - Save state

    private enum SaveStatus: Equatable {
        case idle, saving, saved, failed(String)
        static func == (lhs: SaveStatus, rhs: SaveStatus) -> Bool {
            switch (lhs, rhs) {
            case (.idle, .idle), (.saving, .saving), (.saved, .saved): return true
            case (.failed(let a), .failed(let b)):                     return a == b
            default:                                                   return false
            }
        }
    }

    @State private var saveStatus: SaveStatus = .idle

    // MARK: - Body

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                strategyBadge

                // Original + mask side-by-side
                LazyVGrid(
                    columns: [GridItem(.flexible()), GridItem(.flexible())],
                    spacing: 12
                ) {
                    imageCard(label: "Original", image: result.originalImage,
                              background: Color(uiColor: .secondarySystemBackground))
                    imageCard(label: "Mask",     image: result.maskImage,
                              background: .black)
                }

                // Full-width extracted garment on checkered background
                VStack(alignment: .leading, spacing: 8) {
                    Text("Extracted Garment")
                        .font(.subheadline.bold())
                        .foregroundStyle(.secondary)

                    Image(uiImage: result.extractedImage)
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: .infinity)
                        .background { CheckerboardView() }
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                        .shadow(radius: 4)
                }

                // ── Action buttons ───────────────────────────────────────────

                // Save to Photos
                Button {
                    Task { await performSave() }
                } label: {
                    saveButtonLabel
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding()
                        .background(saveButtonBackground, in: RoundedRectangle(cornerRadius: 12))
                        .foregroundStyle(.white)
                }
                .disabled(saveStatus == .saving || saveStatus == .saved)
                .animation(.default, value: saveStatus)

                // Add to Canvas
                Button(action: onAddToCanvas) {
                    Label("Add to Canvas", systemImage: "plus.rectangle.on.rectangle")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding()
                        .background(Color.accentColor, in: RoundedRectangle(cornerRadius: 12))
                        .foregroundStyle(.white)
                }
            }
            .padding()
        }
    }

    // MARK: - Save helpers

    private func performSave() async {
        saveStatus = .saving
        do {
            try await PhotoSaveService.save(result.extractedImage)
            saveStatus = .saved
        } catch {
            saveStatus = .failed(error.localizedDescription)
        }
    }

    @ViewBuilder
    private var saveButtonLabel: some View {
        switch saveStatus {
        case .idle:
            Label("Save to Photos", systemImage: "square.and.arrow.down")
        case .saving:
            Label("Saving…", systemImage: "arrow.triangle.2.circlepath")
        case .saved:
            Label("Saved to Photos", systemImage: "checkmark.circle.fill")
        case .failed:
            Label("Save Failed — Tap to Retry", systemImage: "exclamationmark.circle.fill")
        }
    }

    private var saveButtonBackground: Color {
        switch saveStatus {
        case .idle, .saving: return .secondary
        case .saved:         return .green
        case .failed:        return .red
        }
    }

    // MARK: - Sub-views

    private var strategyBadge: some View {
        Label(result.strategy.displayName, systemImage: result.strategy.systemImage)
            .font(.caption.bold())
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(result.strategy.accentColor.opacity(0.15), in: Capsule())
            .foregroundStyle(result.strategy.accentColor)
    }

    private func imageCard(label: String, image: UIImage, background: Color) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label)
                .font(.caption.bold())
                .foregroundStyle(.secondary)
            Image(uiImage: image)
                .resizable()
                .scaledToFit()
                .background(background)
                .clipShape(RoundedRectangle(cornerRadius: 10))
        }
    }
}

// MARK: - Checkered transparency indicator

private struct CheckerboardView: View {
    private let tileSize: CGFloat = 14

    var body: some View {
        Canvas { ctx, size in
            let cols = Int(size.width  / tileSize) + 1
            let rows = Int(size.height / tileSize) + 1
            for row in 0..<rows {
                for col in 0..<cols {
                    let light = (row + col) % 2 == 0
                    ctx.fill(
                        Path(CGRect(x: CGFloat(col) * tileSize,
                                    y: CGFloat(row) * tileSize,
                                    width:  tileSize,
                                    height: tileSize)),
                        with: .color(light ? Color(white: 0.82) : Color(white: 0.68))
                    )
                }
            }
        }
    }
}
