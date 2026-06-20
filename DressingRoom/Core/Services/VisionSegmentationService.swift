@preconcurrency import Vision   // VNRequest types predate Swift Concurrency; suppress Sendable warnings
import UIKit
import CoreImage

// MARK: - Framework role
//
// Vision provides the CPU/Neural Engine inference that turns raw pixels into
// semantic masks.  This service wraps two complementary request types:
//
//   VNGenerateForegroundInstanceMaskRequest  (iOS 17+)
//     Produces pixel-accurate masks for distinct foreground objects without
//     needing to know what those objects *are*.  For product photos (garment
//     on a white / studio background) this is nearly perfect.  On person photos
//     the "foreground" is the whole person, not just the clothes.
//
//   VNGeneratePersonSegmentationRequest  (iOS 15+)
//     Isolates the full human silhouette from any background.  Combined with
//     VNDetectHumanBodyPoseRequest, we estimate which part of the silhouette
//     carries the dominant garment (torso = shirt/jacket, lower = pants/skirt).
//
// ⚠️  Apple's Vision framework has NO dedicated clothing-segmentation request.
//     There is no VNDetectClothingRequest.  The region-refinement via body pose
//     is a heuristic, not semantic understanding.  A custom Core ML model
//     trained on fashion datasets would give far superior garment boundaries.

actor VisionSegmentationService {

    // MARK: - Public

    /// Segments the dominant clothing region from `image`.
    /// Tries foreground-instance first; falls back to person segmentation.
    func segmentClothing(from image: UIImage) async throws -> SegmentationOutput {
        guard let cgImage = image.cgImage else {
            throw ProcessingError.unsupportedImageFormat
        }

        // Strategy 1 — works great for product / flat-lay photos.
        if let output = try? await foregroundInstanceSegmentation(cgImage: cgImage, original: image) {
            return output
        }

        // Strategy 2 — person photos (casual shots, try-on, fashion portraits).
        // Also wrapped in try? so a total Vision infrastructure failure (e.g.
        // "could not create inference context" on Simulator) surfaces as
        // noClothingDetected rather than a raw Vision error string.
        if let output = try? await personSegmentation(cgImage: cgImage, original: image) {
            return output
        }

        throw ProcessingError.noClothingDetected
    }

    // MARK: - Strategy 1: Foreground Instance Segmentation

    /// Uses VNGenerateForegroundInstanceMaskRequest to segment every distinct
    /// foreground object, then generates a scaled grayscale mask for all of them.
    ///
    /// "All instances" is intentional here: for a clothing product photo every
    /// foreground pixel IS the garment.  Selecting only the largest instance would
    /// require a pixel-counting pass that adds latency without meaningful benefit
    /// for typical fashion photography.
    private func foregroundInstanceSegmentation(
        cgImage: CGImage,
        original: UIImage
    ) async throws -> SegmentationOutput {

        // Keep handler and request as locals — generateScaledMaskForImage requires
        // the *same* handler instance that was used for perform().
        let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
        let request = VNGenerateForegroundInstanceMaskRequest()

        // ⚠️  WHY NO COMPLETION HANDLER?
        // When Vision encounters an error it BOTH calls the completion handler
        // with the error AND throws from handler.perform().  A pattern that calls
        // continuation.resume() in both places causes the
        // "SWIFT TASK CONTINUATION MISUSE: tried to resume its continuation more
        // than once" crash.
        //
        // The safe pattern — used here and in personSegmentation — is:
        //   1. Perform synchronously on a background thread (one resume path).
        //   2. Read request.results after perform returns (no concurrent access).
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            DispatchQueue.global(qos: .userInitiated).async {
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

        guard let observation = request.results?.first as? VNInstanceMaskObservation,
              !observation.allInstances.isEmpty else {
            throw ProcessingError.noClothingDetected
        }

        do {
            // generateScaledMaskForImage returns a CVPixelBuffer at the same
            // resolution as the input image (white = selected, black = background).
            let maskBuffer = try observation.generateScaledMaskForImage(
                forInstances: observation.allInstances,
                from: handler
            )
            return SegmentationOutput(
                originalImage: original,
                maskCIImage: CIImage(cvPixelBuffer: maskBuffer),
                strategy: .foregroundInstance
            )
        } catch {
            throw ProcessingError.maskGenerationFailed
        }
    }

    // MARK: - Strategy 2: Person Segmentation + Body Pose

    /// Combines VNGeneratePersonSegmentationRequest (person silhouette) with
    /// VNDetectHumanBodyPoseRequest (joint positions) to crop the mask to the
    /// most visually dominant clothing region.
    private func personSegmentation(
        cgImage: CGImage,
        original: UIImage
    ) async throws -> SegmentationOutput {

        // ── Step 1: Person silhouette (required, with quality fallback) ───────
        //
        // .accurate uses a large model (E5RT) unavailable on iOS Simulators
        // and some older devices — that request fails with "E5RT is not supported".
        // Retrying through .balanced then .fast uses progressively lighter models
        // that work universally, so we always get a result if any person
        // segmentation is available at all.
        let qualities: [VNGeneratePersonSegmentationRequest.QualityLevel] = [.accurate, .balanced, .fast]
        var personObservation: VNPixelBufferObservation?
        var lastError: Error = ProcessingError.noClothingDetected

        for quality in qualities {
            let req = VNGeneratePersonSegmentationRequest()
            req.qualityLevel = quality
            req.outputPixelFormat = kCVPixelFormatType_OneComponent8

            // Use a non-throwing continuation so a failure here can be caught
            // and retried with the next quality level rather than propagated.
            let result: Result<Void, Error> = await withCheckedContinuation { continuation in
                DispatchQueue.global(qos: .userInitiated).async {
                    let h = VNImageRequestHandler(cgImage: cgImage, options: [:])
                    do {
                        try h.perform([req])
                        continuation.resume(returning: .success(()))
                    } catch {
                        continuation.resume(returning: .failure(error))
                    }
                }
            }

            switch result {
            case .success:
                personObservation = req.results?.first
            case .failure(let e):
                lastError = ProcessingError.segmentationFailed(e.localizedDescription)
            }

            if personObservation != nil { break }
        }

        guard let personObs = personObservation else {
            // Log the technical Vision error for debugging, but surface a
            // user-friendly message.  Errors such as "E5RT is not supported" or
            // "could not create inference context" are infrastructure issues
            // (Simulator, missing model, memory pressure) — not actionable by
            // the user and confusing if shown verbatim.
            print("[VisionSegmentationService] All quality levels failed. Last error: \(lastError.localizedDescription)")
            throw ProcessingError.noClothingDetected
        }

        let maskCI    = CIImage(cvPixelBuffer: personObs.pixelBuffer)
        let imageSize = CGSize(width: cgImage.width, height: cgImage.height)

        // ── Step 2: Body pose (optional) ──────────────────────────────────────
        //
        // Failure is silently ignored — we fall back to the full silhouette.
        let poseReq = VNDetectHumanBodyPoseRequest()
        await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
            DispatchQueue.global(qos: .userInitiated).async {
                let h = VNImageRequestHandler(cgImage: cgImage, options: [:])
                try? h.perform([poseReq])
                cont.resume()
            }
        }

        if let pose     = poseReq.results?.first,
           let refined  = Self.refineToClothingRegion(maskCI: maskCI, pose: pose, imageSize: imageSize) {
            return SegmentationOutput(originalImage: original, maskCIImage: refined, strategy: .personWithPose)
        }

        return SegmentationOutput(originalImage: original, maskCIImage: maskCI, strategy: .personSilhouette)
    }

    // MARK: - Pose-based region refinement (nonisolated — no actor state needed)

    /// Crops the person mask to the most prominent clothing region by analysing
    /// body-pose keypoints.
    ///
    /// Coordinate note: Vision keypoints use a bottom-left origin with y increasing
    /// upward (same as Core Image).  We can use Vision y values directly as CIImage
    /// pixel offsets after scaling by the mask height.
    private nonisolated static func refineToClothingRegion(
        maskCI: CIImage,
        pose: VNHumanBodyPoseObservation,
        imageSize: CGSize
    ) -> CIImage? {

        let leftShoulder  = validPoint(.leftShoulder,  in: pose)
        let rightShoulder = validPoint(.rightShoulder, in: pose)
        let leftHip       = validPoint(.leftHip,       in: pose)
        let rightHip      = validPoint(.rightHip,      in: pose)
        let leftAnkle     = validPoint(.leftAnkle,     in: pose)
        let rightAnkle    = validPoint(.rightAnkle,    in: pose)

        let shoulders = [leftShoulder, rightShoulder].compactMap { $0 }
        let hips      = [leftHip,      rightHip     ].compactMap { $0 }
        let ankles    = [leftAnkle,    rightAnkle   ].compactMap { $0 }

        // Need at least one shoulder to estimate anything useful.
        guard !shoulders.isEmpty else { return nil }

        let padding: CGFloat = 0.07  // fractional padding so garment edges aren't clipped

        // Vision y: 0 = bottom of image, 1 = top of image.
        // "max y" of shoulders = the higher shoulder in the image.
        let shoulderTopY = shoulders.map(\.y).max()!
        let hipBottomY   = hips.map(\.y).min() ?? (shoulderTopY - 0.4)
        let ankleBottomY = ankles.map(\.y).min() ?? 0.0

        // Choose torso vs lower-body based on proportional height in the mask.
        let torsoHeight    = shoulderTopY - hipBottomY
        let lowerBodyHeight = hipBottomY - ankleBottomY

        let regionTopY:    CGFloat  // in Vision coords (y up from bottom)
        let regionBottomY: CGFloat

        if !hips.isEmpty && torsoHeight >= lowerBodyHeight * 0.5 {
            // Shirt / jacket / dress top — shoulder line to hip line.
            regionTopY    = min(1.0, shoulderTopY + padding)
            regionBottomY = max(0.0, hipBottomY   - padding)
        } else if !ankles.isEmpty {
            // Pants / skirt / dress bottom — hip line to ankle line.
            regionTopY    = min(1.0, hipBottomY  + padding)
            regionBottomY = max(0.0, ankleBottomY - padding)
        } else {
            // Fallback: everything from shoulders down.
            regionTopY    = min(1.0, shoulderTopY + padding)
            regionBottomY = max(0.0, hipBottomY   - padding)
        }

        guard regionTopY > regionBottomY else { return nil }

        // Convert Vision normalized coords → pixel coords in mask space.
        let maskExtent = maskCI.extent
        let pixelRect = CGRect(
            x: 0,
            y: regionBottomY * maskExtent.height,
            width: maskExtent.width,
            height: (regionTopY - regionBottomY) * maskExtent.height
        )

        // White rectangle for the garment region; black everywhere else.
        let regionMask = CIImage(color: CIColor.white).cropped(to: pixelRect)
        let blackBg    = CIImage(color: CIColor.black).cropped(to: maskExtent)
        let regionCI   = regionMask.composited(over: blackBg)

        // Multiply: keeps person mask pixels only inside the clothing region.
        return maskCI.applyingFilter("CIMultiplyCompositing", parameters: [
            kCIInputBackgroundImageKey: regionCI
        ])
    }

    /// Returns the normalised point for `joint` only if its confidence is
    /// above the minimum reliable threshold.
    private nonisolated static func validPoint(
        _ joint: VNHumanBodyPoseObservation.JointName,
        in pose: VNHumanBodyPoseObservation
    ) -> CGPoint? {
        guard let point = try? pose.recognizedPoint(joint),
              point.confidence > 0.3 else { return nil }
        return point.location   // normalised (0…1), Vision coords
    }
}
