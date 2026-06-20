import SwiftUI

// MARK: - Strategy

/// Describes which Vision pipeline produced the segmentation result.
/// Surfaced in the UI so the user understands what they're looking at.
enum SegmentationStrategy {
    /// DeepFashion2 Core ML model — category-aware, highest quality.
    /// `categoryName` is the detected DeepFashion2Category.displayName.
    case deepFashion2(categoryName: String)
    /// VNGenerateForegroundInstanceMaskRequest (iOS 17+).
    /// Best for product photos: clothing on a plain/mannequin background.
    case foregroundInstance
    /// VNGeneratePersonSegmentationRequest — full person silhouette.
    /// Used when foreground-instance segmentation finds nothing.
    case personSilhouette
    /// Person silhouette further cropped to the dominant clothing region
    /// using VNDetectHumanBodyPoseRequest keypoints.
    case personWithPose
}

extension SegmentationStrategy {
    var displayName: String {
        switch self {
        case .deepFashion2(let name): return name
        case .foregroundInstance:     return "Foreground Isolation"
        case .personSilhouette:       return "Person Silhouette"
        case .personWithPose:         return "Clothing Region"
        }
    }

    var systemImage: String {
        switch self {
        case .deepFashion2:       return "brain.head.profile"
        case .foregroundInstance: return "person.crop.rectangle"
        case .personSilhouette:   return "figure.stand"
        case .personWithPose:     return "tshirt"
        }
    }

    var accentColor: Color {
        switch self {
        case .deepFashion2:       return .orange
        case .foregroundInstance: return .blue
        case .personSilhouette:   return .purple
        case .personWithPose:     return .green
        }
    }
}

// MARK: - Pipeline types

/// Raw output from VisionSegmentationService — carries the lazy CIImage mask
/// before Core Image refinement.  Marked @unchecked Sendable because CIImage
/// and UIImage are immutable reference types safe to pass across actor boundaries.
struct SegmentationOutput: @unchecked Sendable {
    let originalImage: UIImage
    /// Grayscale CIImage (white = keep, black = remove) in Core Image coordinates.
    let maskCIImage: CIImage
    let strategy: SegmentationStrategy
}

/// Final, display-ready result after the full Vision → Core Image pipeline.
struct SegmentationResult: @unchecked Sendable {
    /// User's original photo, orientation-normalised.
    let originalImage: UIImage
    /// Grayscale mask image for display.
    let maskImage: UIImage
    /// Garment on transparent background — ready for the canvas.
    let extractedImage: UIImage
    let strategy: SegmentationStrategy
}
