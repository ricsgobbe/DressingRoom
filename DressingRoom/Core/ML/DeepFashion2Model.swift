import CoreML
@preconcurrency import Vision   // VNCoreMLRequest pre-dates Swift Concurrency; suppress Sendable warnings
import UIKit
import CoreImage

// MARK: - Model errors

enum ModelError: LocalizedError {
    case modelFileNotFound
    case unsupportedOutputType(String)
    case unsupportedDataType(String)

    var errorDescription: String? {
        switch self {
        case .modelFileNotFound:
            return """
            DeepFashion2Seg.mlpackage is not in the app bundle. \
            Run Scripts/convert_clothes_segformer.py to prepare the \
            model, then add it to the DressingRoom target.
            """
        case .unsupportedOutputType(let t):
            return "Unrecognised model output type '\(t)'. Expected an MLMultiArray class-index map."
        case .unsupportedDataType(let t):
            return "Expected Float32 model output, got '\(t)'."
        }
    }
}

// MARK: - DeepFashion2Model

/// Wraps the Core ML clothes-segmentation model produced by
/// `Scripts/convert_clothes_segformer.py` (segformer_b2_clothes, ATR labels).
///
/// ## Model interface
///
/// Input
///   name:  "input_image"
///   type:  Image, fixed 512 × 512 (Core ML scales pixels to [0,1];
///          ImageNet normalisation is baked into the model graph).
///
/// Output
///   name:  "outputMask"
///   type:  MultiArray Float32, shape [512, 512]
///          Per-pixel ARGMAX class index (0 = background, 1–17 = ATR parts).
///
/// The garment mask is the union of the clothing classes; the dominant clothing
/// class supplies the display label.
final class DeepFashion2Model {

    // The .mlpackage is added to the Xcode target with this name; Xcode's Core ML
    // compiler turns it into "DeepFashion2Seg.mlmodelc" inside the app bundle,
    // which is what we load at runtime.
    static let bundleResourceName      = "DeepFashion2Seg"
    static let bundleResourceExtension = "mlmodelc"

    private let visionModel: VNCoreMLModel

    // MARK: - ATR clothing classes
    //
    // ATR label set produced by segformer_b2_clothes:
    //   0 Background  1 Hat   2 Hair   3 Sunglasses   4 Upper-clothes
    //   5 Skirt   6 Pants   7 Dress   8 Belt   9 Left-shoe  10 Right-shoe
    //   11 Face  12 Left-leg  13 Right-leg  14 Left-arm  15 Right-arm
    //   16 Bag   17 Scarf
    //
    // We keep the wearable garments (and hat/belt/scarf), excluding skin, hair,
    // face, shoes, bag and accessories like sunglasses.
    private static let clothingClassNames: [Int: String] = [
        1:  "Hat",
        4:  "Top",
        5:  "Skirt",
        6:  "Pants",
        7:  "Dress",
        8:  "Belt",
        17: "Scarf",
    ]

    // MARK: - Init

    /// Throws `ModelError.modelFileNotFound` when the `.mlpackage` is absent.
    /// `DeepFashion2SegmentationService` catches this and falls back gracefully.
    init() throws {
        guard let url = Bundle.main.url(
            forResource: Self.bundleResourceName,
            withExtension: Self.bundleResourceExtension
        ) else {
            throw ModelError.modelFileNotFound
        }

        let config            = MLModelConfiguration()
        config.computeUnits   = .all   // Neural Engine + GPU when available
        let mlModel           = try MLModel(contentsOf: url, configuration: config)
        visionModel           = try VNCoreMLModel(for: mlModel)
    }

    // MARK: - Inference

    /// Runs inference on `image` and returns:
    ///  - A greyscale `CIImage` mask (white = garment, black = background),
    ///    already scaled to `image`'s pixel dimensions.
    ///  - The detected clothing category's display name.
    func predictMask(
        for image: UIImage
    ) async throws -> (mask: CIImage, categoryName: String) {

        guard let cgImage = image.cgImage else {
            throw ProcessingError.unsupportedImageFormat
        }

        let imageSize = CGSize(width: cgImage.width, height: cgImage.height)

        // No completion handler — see VisionSegmentationService.foregroundInstanceSegmentation
        // for the full explanation of the double-resume crash this avoids.
        let request = VNCoreMLRequest(model: visionModel)
        // .scaleFill stretches the image to the model's square input; because the
        // mask is scaled back to the original dimensions with independent x/y
        // factors (see floatPixelsToCIImage), the distortion is exactly undone.
        request.imageCropAndScaleOption = .scaleFill

        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            DispatchQueue.global(qos: .userInitiated).async {
                let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
                do {
                    try handler.perform([request])
                    continuation.resume()
                } catch {
                    continuation.resume(
                        throwing: ProcessingError.segmentationFailed(error.localizedDescription)
                    )
                }
            }
        }

        return try Self.parseObservations(request.results, targetSize: imageSize)
    }

    // MARK: - Output parsing (nonisolated — pure computation, no actor state)

    private static func parseObservations(
        _ observations: [VNObservation]?,
        targetSize: CGSize
    ) throws -> (mask: CIImage, categoryName: String) {

        guard let observations, !observations.isEmpty else {
            throw ProcessingError.noClothingDetected
        }

        guard let featureObs = observations.first as? VNCoreMLFeatureValueObservation,
              let array = featureObs.featureValue.multiArrayValue else {
            let typeName = type(of: observations.first!).description()
            throw ModelError.unsupportedOutputType(typeName)
        }

        return try parseClassIndexMap(array, targetSize: targetSize)
    }

    // MARK: - Class-index map → garment mask

    /// Parses a Float32 argmax class-index map of shape [H, W] and builds a
    /// binary mask covering every clothing class, labelled with the dominant one.
    private static func parseClassIndexMap(
        _ array: MLMultiArray,
        targetSize: CGSize
    ) throws -> (mask: CIImage, categoryName: String) {

        guard array.shape.count == 2 else {
            throw ProcessingError.segmentationFailed(
                "Expected 2-D output [H, W]; got \(array.shape.count)-D."
            )
        }
        guard array.dataType == .float32 else {
            throw ModelError.unsupportedDataType("\(array.dataType)")
        }

        let maskH = array.shape[0].intValue
        let maskW = array.shape[1].intValue

        // Element strides (NOT byte strides) for [row, col] indexing.
        let s0 = array.strides[0].intValue
        let s1 = array.strides[1].intValue
        let ptr = array.dataPointer.assumingMemoryBound(to: Float32.self)

        // ── 1. Build the binary garment mask + count pixels per clothing class ──
        var pixels = [Float](repeating: 0, count: maskW * maskH)
        var counts: [Int: Int] = [:]

        for h in 0..<maskH {
            for w in 0..<maskW {
                let cls = Int(ptr[h * s0 + w * s1].rounded())
                if clothingClassNames[cls] != nil {
                    pixels[h * maskW + w] = 1.0
                    counts[cls, default: 0] += 1
                }
            }
        }

        // ── 2. Reject if no clothing pixels — fall back to Vision ──────────────
        guard let (dominantClass, _) = counts.max(by: { $0.value < $1.value }) else {
            throw ProcessingError.noClothingDetected
        }
        let categoryName = clothingClassNames[dominantClass] ?? "Garment"

        let maskCI = floatPixelsToCIImage(pixels, width: maskW, height: maskH,
                                          targetSize: targetSize)
        return (maskCI, categoryName)
    }

    // MARK: - Float pixel array → CIImage

    /// Packs a Float [0, 1] array into a `kCVPixelFormatType_OneComponent32Float`
    /// CVPixelBuffer and wraps it in a CIImage, then scales to `targetSize`.
    ///
    /// Using Float32 pixel format preserves sub-pixel probability gradients that
    /// CIGaussianBlur in ImageMaskProcessor uses for smooth alpha edges.
    private static func floatPixelsToCIImage(
        _ pixels: [Float],
        width: Int,
        height: Int,
        targetSize: CGSize
    ) -> CIImage {

        var pixelBuffer: CVPixelBuffer?
        let attrs: [CFString: Any] = [
            kCVPixelBufferCGImageCompatibilityKey: true,
            kCVPixelBufferMetalCompatibilityKey:   true
        ]
        CVPixelBufferCreate(
            kCFAllocatorDefault,
            width, height,
            kCVPixelFormatType_OneComponent32Float,
            attrs as CFDictionary,
            &pixelBuffer
        )

        if let buffer = pixelBuffer {
            CVPixelBufferLockBaseAddress(buffer, [])
            let dst = CVPixelBufferGetBaseAddress(buffer)!
                .assumingMemoryBound(to: Float.self)
            pixels.withUnsafeBufferPointer { src in
                dst.update(from: src.baseAddress!, count: width * height)
            }
            CVPixelBufferUnlockBaseAddress(buffer, [])
        }

        // Explicit closure avoids ambiguity between CIImage(cvPixelBuffer:)
        // and CIImage(cvImageBuffer:) — both accept CVPixelBuffer.
        let ci = pixelBuffer.map { CIImage(cvPixelBuffer: $0) } ?? CIImage.empty()

        // Scale to the original image dimensions so ImageMaskProcessor can
        // blend the mask directly without any additional resize step.
        let sx = targetSize.width  / CGFloat(width)
        let sy = targetSize.height / CGFloat(height)
        return ci.transformed(by: CGAffineTransform(scaleX: sx, y: sy))
    }
}
