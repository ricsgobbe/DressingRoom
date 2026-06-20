import SwiftUI
import Combine

/// Shown while the Vision + Core Image pipeline is running.
struct ProcessingStateView: View {
    // Simple phase-cycling label so the UI feels responsive during the ~1–3 s wait.
    @State private var phase = 0
    private let steps = [
        "Analysing image…",
        "Running segmentation…",
        "Refining edges…"
    ]
    private let timer = Timer.publish(every: 1.2, on: .main, in: .common).autoconnect()

    var body: some View {
        VStack(spacing: 20) {
            ProgressView()
                .scaleEffect(1.6)
                .tint(.accentColor)

            Text(steps[phase])
                .font(.headline)
                .foregroundStyle(.primary)
                .animation(.default, value: phase)

            Text("Vision · Core Image · Core ML")
                .font(.caption)
                .foregroundStyle(.tertiary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onReceive(timer) { _ in
            phase = (phase + 1) % steps.count
        }
    }
}

#Preview {
    ProcessingStateView()
}
