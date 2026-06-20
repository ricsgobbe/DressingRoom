import CoreImage
import CoreImage.CIFilterBuiltins
import UIKit

// MARK: - Framework role
//
// Core Image provides a lazy, GPU-accelerated filter graph that runs entirely
// off the main thread inside this actor.  No pixel data is copied until the
// final ciContext.createCGImage() call, which keeps peak memory low.
//
// Pipeline:
//   1. scaleMask      — resize Vision's mask to the original image resolution.
//   2. refineMaskEdges — CIMorphologyRectangleMaximum fills gaps,
//                        CIGaussianBlur smooths the boundary,
//                        CIColorClamp normalises values to [0,1].
//   3. applyMask      — CIBlendWithAlphaMask composites the garment over a
//                        transparent background using the refined mask as alpha.
//   4. createCGImage  — GPU render → CGImage with premultiplied RGBA8 alpha.

actor ImageMaskProcessor {

    // Shared CIContext: GPU-backed, reused for all renders to avoid the cost
    // of rebuilding the Metal pipeline on every call.
    private let ciContext = CIContext(options: [
        .useSoftwareRenderer: false,
        .workingColorSpace: CGColorSpaceCreateDeviceRGB() as Any
    ])

    // MARK: - Public

    func process(output: SegmentationOutput) throws -> SegmentationResult {
        guard let originalCG = output.originalImage.cgImage else {
            throw ProcessingError.unsupportedImageFormat
        }

        // Build the original as a CIImage (no pixel copy — just a reference).
        let originalCI = CIImage(cgImage: originalCG)
        // The finite, known output rect.  Edge-refinement (blur) and the
        // transparent-background composite below both produce images with a
        // larger — sometimes infinite — extent, so every render is explicitly
        // clipped to this rect.  Rendering `from:` an infinite extent makes
        // createCGImage return nil (which surfaced as a bogus "memory" error).
        let outputRect = originalCI.extent

        // 1. Align the mask to the original image's pixel dimensions.
        let scaledMask = scaleMask(output.maskCIImage, toMatch: originalCI)

        // 2. Smooth and fill the mask edges.
        let refinedMask = refineMaskEdges(scaledMask)

        // 3. Generate the displayable greyscale mask image.
        guard let maskCG = ciContext.createCGImage(refinedMask, from: outputRect) else {
            throw ProcessingError.memoryPressure
        }

        // 4. Composite garment over transparency.
        let extractedCI = applyMask(refinedMask, to: originalCI)

        // 5. Render with full alpha channel.
        //    kCIFormatRGBA8 ensures the CGImage retains the alpha layer so the
        //    UIImage displays on a transparent background in the canvas.
        guard let extractedCG = ciContext.createCGImage(
            extractedCI,
            from: outputRect,
            format: .RGBA8,
            colorSpace: CGColorSpaceCreateDeviceRGB()
        ) else {
            throw ProcessingError.memoryPressure
        }

        return SegmentationResult(
            originalImage: output.originalImage,
            maskImage: UIImage(cgImage: maskCG),
            extractedImage: UIImage(cgImage: extractedCG),
            strategy: output.strategy
        )
    }

    // MARK: - Scale

    /// Scales the Vision mask to exactly match the original image extent.
    /// Vision's person-segmentation mask is often smaller than the source photo
    /// (e.g. 512 × 384 for a 4032 × 3024 original).
    private func scaleMask(_ mask: CIImage, toMatch original: CIImage) -> CIImage {
        let sx = original.extent.width  / mask.extent.width
        let sy = original.extent.height / mask.extent.height
        guard abs(sx - 1.0) > 0.001 || abs(sy - 1.0) > 0.001 else { return mask }
        return mask.transformed(by: CGAffineTransform(scaleX: sx, y: sy))
    }

    // MARK: - Edge refinement

    /// Applies a three-stage refinement to remove small holes and jagged edges:
    ///
    ///  • CIMorphologyRectangleMaximum (dilation): expands white regions slightly,
    ///    filling tiny gaps caused by fine-grained hair or fabric texture.
    ///
    ///  • CIGaussianBlur: feathers the hard mask boundary into a smooth gradient,
    ///    which CIBlendWithAlphaMask later converts to a gentle alpha transition.
    ///
    ///  • CIColorClamp: restores values outside [0,1] introduced by the blur.
    private func refineMaskEdges(_ mask: CIImage) -> CIImage {
        let dilated = mask.applyingFilter("CIMorphologyRectangleMaximum", parameters: [
            "inputWidth":  NSNumber(value: 3),
            "inputHeight": NSNumber(value: 3)
        ])

        let blurred = dilated.applyingFilter("CIGaussianBlur", parameters: [
            kCIInputRadiusKey: NSNumber(value: 1.5)
        ])

        return blurred.applyingFilter("CIColorClamp", parameters: [
            "inputMinComponents": CIVector(x: 0, y: 0, z: 0, w: 0),
            "inputMaxComponents": CIVector(x: 1, y: 1, z: 1, w: 1)
        ])
    }

    // MARK: - Compositing

    /// CIBlendWithAlphaMask: sets the output alpha to the mask's luminance.
    /// Where the mask is white (1.0) → garment pixel at full opacity.
    /// Where the mask is black (0.0) → transparent (background removed).
    /// The feathered grey ramp from the Gaussian blur produces smooth edges.
    private func applyMask(_ mask: CIImage, to image: CIImage) -> CIImage {
        // A CIImage backed by a solid clear colour acts as the transparent
        // background.  CIImage(color:) is infinite, so crop it to the image
        // bounds — otherwise the blended result inherits an infinite extent and
        // can't be rendered to a CGImage.
        let transparentBg = CIImage(color: CIColor(red: 0, green: 0, blue: 0, alpha: 0))
            .cropped(to: image.extent)

        // CIBlendWithMask interpolates by the mask's *luminance* (white = keep
        // the garment, black = transparent background).  CIBlendWithAlphaMask
        // would instead key off the mask's alpha channel — which is 1.0
        // everywhere here, so it kept the whole photo.
        return image.applyingFilter("CIBlendWithMask", parameters: [
            kCIInputBackgroundImageKey: transparentBg,
            kCIInputMaskImageKey: mask
        ])
    }
}
