import UIKit

/// Primary segmentation service. Uses the bundled DeepFashion2 Core ML model
/// when available; otherwise falls back to Vision-native segmentation.
///
/// Fallback chain
/// ──────────────
///  1. DeepFashion2 Core ML model  (category-aware, best quality)
///       ↓ model file absent OR confidence too low
///  2. VisionSegmentationService   (foreground instance → person + pose)
///
/// This design means the app ships and works without the model file, and gains
/// improved segmentation the moment DeepFashion2Seg.mlpackage is added to the
/// bundle. No code changes required after adding the model.
actor DeepFashion2SegmentationService {

    // MARK: - Dependencies

    private let model: DeepFashion2Model?
    private let fallback = VisionSegmentationService()

    // MARK: - Init

    // @MainActor because DeepFashion2Model.init() is implicitly @MainActor
    // (SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor project setting).
    // This init is always called from GarmentExtractionViewModel, which is
    // @MainActor, so the annotation is correct and safe.
    @MainActor
    init() {
        do {
            model = try DeepFashion2Model()
        } catch {
            model = nil
            // Surface a clear diagnostic message during development.
            print("""
            [DeepFashion2] ⚠️  \(error.localizedDescription)
            Falling back to Vision-native segmentation.
            """)
        }
    }

    // MARK: - Public

    /// Segments the dominant clothing item in `image`.
    ///
    /// - If the DeepFashion2 model is available and confident: returns a
    ///   category-labelled `SegmentationOutput`.
    /// - If the model finds nothing (low confidence): uses the Vision fallback
    ///   so the user still gets a result instead of an error.
    /// - If the model file is absent: transparently uses the Vision fallback.
    func segmentClothing(from image: UIImage) async throws -> SegmentationOutput {
        if let model {
            do {
                let (maskCI, categoryName) = try await model.predictMask(for: image)
                return SegmentationOutput(
                    originalImage: image,
                    maskCIImage: maskCI,
                    strategy: .deepFashion2(categoryName: categoryName)
                )
            } catch ProcessingError.noClothingDetected {
                // Model ran successfully but found no clothing with sufficient
                // confidence — try Vision for a second opinion.
                return try await fallback.segmentClothing(from: image)
            }
            // Other errors (OOM, corrupt model output) propagate to the caller.
        }

        return try await fallback.segmentClothing(from: image)
    }
}
