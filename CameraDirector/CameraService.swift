import AVFoundation

enum CameraError: LocalizedError {
    case accessDenied
    case unavailable
    case notRunning
    case noPhotoData

    var errorDescription: String? {
        switch self {
        case .accessDenied: "Allow camera access in Settings"
        case .unavailable: "The back camera is unavailable"
        case .notRunning: "The camera is not running"
        case .noPhotoData: "The photo could not be read"
        }
    }
}

/// Owns the capture session. Session state is only touched on `queue`.
final class CameraService: NSObject, @unchecked Sendable {
    let session = AVCaptureSession()

    private let queue = DispatchQueue(label: "camera.session")
    private let output = AVCapturePhotoOutput()
    private var isConfigured = false
    private var pending: [Int64: CheckedContinuation<Data, Error>] = [:]

    func start() async throws {
        guard await AVCaptureDevice.requestAccess(for: .video) else {
            throw CameraError.accessDenied
        }
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            queue.async {
                do {
                    try self.configureIfNeeded()
                    if !self.session.isRunning { self.session.startRunning() }
                    continuation.resume()
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    func stop() {
        queue.async {
            if self.session.isRunning { self.session.stopRunning() }
        }
    }

    /// Takes one full-quality photo and returns its encoded file data.
    func capturePhoto() async throws -> Data {
        try await withCheckedThrowingContinuation { continuation in
            queue.async {
                guard self.session.isRunning else {
                    continuation.resume(throwing: CameraError.notRunning)
                    return
                }
                let settings = self.output.availablePhotoCodecTypes.contains(.hevc)
                    ? AVCapturePhotoSettings(format: [AVVideoCodecKey: AVVideoCodecType.hevc])
                    : AVCapturePhotoSettings()
                settings.photoQualityPrioritization = .quality
                settings.maxPhotoDimensions = self.output.maxPhotoDimensions
                self.pending[settings.uniqueID] = continuation
                self.output.capturePhoto(with: settings, delegate: self)
            }
        }
    }

    private func configureIfNeeded() throws {
        guard !isConfigured else { return }
        guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back) else {
            throw CameraError.unavailable
        }
        let input = try AVCaptureDeviceInput(device: device)

        session.beginConfiguration()
        session.sessionPreset = .photo
        guard session.canAddInput(input), session.canAddOutput(output) else {
            session.commitConfiguration()
            throw CameraError.unavailable
        }
        session.addInput(input)
        session.addOutput(output)
        output.maxPhotoQualityPrioritization = .quality
        session.commitConfiguration()

        // The preset picks the active format on commit, so its photo sizes are only valid now.
        let largest = device.activeFormat.supportedMaxPhotoDimensions.max {
            Int($0.width) * Int($0.height) < Int($1.width) * Int($1.height)
        }
        if let largest { output.maxPhotoDimensions = largest }

        if let connection = output.connection(with: .video), connection.isVideoRotationAngleSupported(90) {
            connection.videoRotationAngle = 90
        }
        isConfigured = true
    }

    private func finish(_ id: Int64, with result: Result<Data, Error>) {
        queue.async {
            self.pending.removeValue(forKey: id)?.resume(with: result)
        }
    }
}

extension CameraService: AVCapturePhotoCaptureDelegate {
    func photoOutput(
        _ output: AVCapturePhotoOutput,
        didFinishProcessingPhoto photo: AVCapturePhoto,
        error: Error?
    ) {
        let result: Result<Data, Error> = if let error {
            .failure(error)
        } else if let data = photo.fileDataRepresentation() {
            .success(data)
        } else {
            .failure(CameraError.noPhotoData)
        }
        finish(photo.resolvedSettings.uniqueID, with: result)
    }

    /// Always called last. Covers captures that ended without delivering a photo.
    func photoOutput(
        _ output: AVCapturePhotoOutput,
        didFinishCaptureFor resolvedSettings: AVCaptureResolvedPhotoSettings,
        error: Error?
    ) {
        finish(resolvedSettings.uniqueID, with: .failure(error ?? CameraError.noPhotoData))
    }
}
