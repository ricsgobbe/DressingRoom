import SwiftUI

@Observable
final class GarmentExtractionViewModel {

    // MARK: - State machine

    enum ProcessingState {
        case idle
        case processing
        case success(SegmentationResult)
        case failure(ProcessingError)
    }

    private(set) var state: ProcessingState = .idle

    // MARK: - Services (actor-isolated — processing runs off the main thread)

    /// Apple Vision's on-device segmentation.  Foreground-instance masking for
    /// product/flat-lay photos, with a person-segmentation + body-pose fallback
    /// for worn-garment shots.  Runs on the Neural Engine on a physical device;
    /// no Core ML model is bundled with the app.
    private let segmentationService = VisionSegmentationService()
    private let maskProcessor       = ImageMaskProcessor()

    // MARK: - Public API

    /// Entry point: normalises + downsamples the image, then runs the full
    /// segmentation → Core Image pipeline asynchronously.
    func process(image: UIImage) async {
        state = .processing
        do {
            let prepared = preprocessImage(image)
            let output   = try await segmentationService.segmentClothing(from: prepared)
            let result   = try await maskProcessor.process(output: output)
            state = .success(result)
        } catch let error as ProcessingError {
            state = .failure(error)
        } catch {
            state = .failure(.segmentationFailed(error.localizedDescription))
        }
    }

    func reset() {
        state = .idle
    }

    // MARK: - Private helpers

    /// Normalises the UIImage orientation so CGImage always has correct pixel
    /// layout (UIImageOrientation.up), then downsamples to ≤ 2 048 px on the
    /// long edge to prevent OOM on very-high-resolution photos.
    private func preprocessImage(_ image: UIImage) -> UIImage {
        let normalized = normalizeOrientation(image)

        let maxDimension: CGFloat = 2048
        let size = normalized.size
        let longest = max(size.width, size.height)
        guard longest > maxDimension else { return normalized }

        let scale   = maxDimension / longest
        let newSize = CGSize(width: (size.width * scale).rounded(),
                             height: (size.height * scale).rounded())

        return UIGraphicsImageRenderer(size: newSize).image { _ in
            normalized.draw(in: CGRect(origin: .zero, size: newSize))
        }
    }

    /// Redraws the image into a context to strip any EXIF rotation, producing a
    /// CGImage whose pixels match the visual orientation.  Without this step,
    /// Vision and Core Image would operate on rotated pixels.
    private func normalizeOrientation(_ image: UIImage) -> UIImage {
        guard image.imageOrientation != .up else { return image }
        return UIGraphicsImageRenderer(size: image.size).image { _ in
            image.draw(in: CGRect(origin: .zero, size: image.size))
        }
    }
}
