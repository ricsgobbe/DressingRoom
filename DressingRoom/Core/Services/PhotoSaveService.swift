import Photos
import UIKit

// MARK: - Errors

enum PhotoSaveError: LocalizedError {
    case accessDenied
    case saveFailed(String)

    var errorDescription: String? {
        switch self {
        case .accessDenied:
            return "Allow DressingRoom to add photos in Settings › Privacy › Photos."
        case .saveFailed(let detail):
            return "Could not save to Photos: \(detail)"
        }
    }
}

// MARK: - Service

/// Saves a UIImage to the user's Photos library.
///
/// Requests `.addOnly` authorisation — the app never reads existing photos,
/// so the narrower permission avoids the full-library prompt.
enum PhotoSaveService {

    /// Saves `image` to the Photos library.
    /// Must be called on the @MainActor (or any context) — PHPhotoLibrary
    /// dispatches the completion handler internally.
    static func save(_ image: UIImage) async throws {
        // Request add-only access (iOS 14+).
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else {
            throw PhotoSaveError.accessDenied
        }

        // PHPhotoLibrary.performChanges completion fires on an arbitrary queue;
        // withCheckedThrowingContinuation resumes the async caller correctly.
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            PHPhotoLibrary.shared().performChanges {
                PHAssetChangeRequest.creationRequestForAsset(from: image)
            } completionHandler: { success, error in
                if success {
                    continuation.resume()
                } else {
                    continuation.resume(
                        throwing: PhotoSaveError.saveFailed(
                            error?.localizedDescription ?? "Unknown Photos error"
                        )
                    )
                }
            }
        }
    }
}
