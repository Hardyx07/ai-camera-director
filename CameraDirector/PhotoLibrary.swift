import Photos

enum PhotoLibraryError: LocalizedError {
    case accessDenied

    var errorDescription: String? { "Allow adding to Photos in Settings" }
}

enum PhotoLibrary {
    static func save(_ data: Data) async throws {
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else {
            throw PhotoLibraryError.accessDenied
        }
        try await PHPhotoLibrary.shared().performChanges {
            PHAssetCreationRequest.forAsset().addResource(with: .photo, data: data, options: nil)
        }
    }
}
