import Foundation

/// All errors that can surface during the garment extraction pipeline.
enum ProcessingError: LocalizedError {
    case noImageProvided
    /// Vision found no foreground instances and no person — nothing to segment.
    case noClothingDetected
    case segmentationFailed(String)
    case maskGenerationFailed
    /// The CGImage backing could not be read (e.g. unsupported HEIC variant).
    case unsupportedImageFormat
    /// createCGImage returned nil — likely OOM on a very large photo.
    case memoryPressure

    var errorDescription: String? {
        switch self {
        case .noImageProvided:
            return "No image was provided for processing."
        case .noClothingDetected:
            return "No clothing could be detected. Try a photo with a clear, prominent garment on a contrasting background."
        case .segmentationFailed(let detail):
            return "Segmentation failed: \(detail)"
        case .maskGenerationFailed:
            return "Could not generate a mask for the detected garment."
        case .unsupportedImageFormat:
            return "This image format is not supported. Please try a JPEG or PNG photo."
        case .memoryPressure:
            return "Not enough memory to process this image. Try selecting a smaller photo."
        }
    }
}
