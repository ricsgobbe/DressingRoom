import XCTest
import UIKit
import CoreImage
@testable import DressingRoom

/// Regression test for the "Not enough memory to process this image" failure:
/// the Core Image composite produced an infinite-extent image, so
/// createCGImage returned nil and the pipeline threw `.memoryPressure`.
final class ImageMaskProcessorTests: XCTestCase {

    func testProcessProducesExtractedImageWithoutMemoryError() async throws {
        let size = CGSize(width: 240, height: 240)

        // A solid image standing in for the user's photo.
        let image = UIGraphicsImageRenderer(size: size).image { ctx in
            UIColor.systemBlue.setFill()
            ctx.fill(CGRect(origin: .zero, size: size))
        }

        // A grayscale mask: white garment region in the centre over black.
        let black = CIImage(color: .black).cropped(to: CGRect(origin: .zero, size: size))
        let white = CIImage(color: .white).cropped(to: CGRect(x: 60, y: 60, width: 120, height: 120))
        let mask  = white.composited(over: black)

        let output = SegmentationOutput(
            originalImage: image,
            maskCIImage: mask,
            strategy: .foregroundInstance
        )

        let processor = ImageMaskProcessor()
        // Pre-fix this threw ProcessingError.memoryPressure.
        let result = try await processor.process(output: output)

        XCTAssertEqual(result.extractedImage.cgImage?.width, Int(size.width))
        XCTAssertEqual(result.extractedImage.cgImage?.height, Int(size.height))
        XCTAssertEqual(result.maskImage.cgImage?.width, Int(size.width))
        // Extracted garment must carry an alpha channel (transparent background).
        let alphaInfo = result.extractedImage.cgImage?.alphaInfo
        XCTAssertNotEqual(alphaInfo, CGImageAlphaInfo.none)
    }
}
