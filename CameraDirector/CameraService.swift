import AVFoundation
import GuidanceEngine

enum CameraSide: String, Sendable { case back, front }

enum CameraError: LocalizedError {
    case accessDenied
    case unavailable(CameraSide)
    case notRunning
    case noPhotoData

    var errorDescription: String? {
        switch self {
        case .accessDenied: "Allow camera access in Settings"
        case .unavailable(let side): "The \(side.rawValue) camera is unavailable"
        case .notRunning: "The camera is not running"
        case .noPhotoData: "The photo could not be read"
        }
    }
}

enum CameraEvent: Sendable {
    case running
    /// `reason` is an `AVCaptureSession.InterruptionReason` raw value, or nil if the app stopped it.
    case paused(reason: Int?)
    case failed(Error)
    case settingFailed(Error)
}

/// Owns the capture session of one camera. Everything below `queue` is only touched on it.
final class CameraService: NSObject, @unchecked Sendable {
    let side: CameraSide
    let session = AVCaptureSession()

    /// The only source of whether the camera is running. Supports one listener.
    let events: AsyncStream<CameraEvent>
    private let eventSink: AsyncStream<CameraEvent>.Continuation

    /// Shared, so that one camera has stopped before the other starts.
    private static let sessionQueue = DispatchQueue(label: "camera.session")
    private let queue = CameraService.sessionQueue
    private let output = AVCapturePhotoOutput()
    private let frames = AVCaptureVideoDataOutput()
    private let tracker: BodyTracker
    private var camera: (device: AVCaptureDevice, zoomRange: ZoomRange)?
    private var zoom = 1.0
    private var freezesMotion = false
    private var shouldRun = false
    private var pending: [Int64: CheckedContinuation<Data, Error>] = [:]

    init(side: CameraSide, tracker: BodyTracker) {
        self.side = side
        self.tracker = tracker
        (events, eventSink) = AsyncStream.makeStream()
        super.init()
    }

    deinit { eventSink.finish() }

    /// Safe to call when already running.
    func start() async throws -> ZoomRange {
        guard await AVCaptureDevice.requestAccess(for: .video) else {
            throw CameraError.accessDenied
        }
        return try await withCheckedThrowingContinuation { continuation in
            queue.async {
                do {
                    let camera = try self.camera ?? self.configure()
                    self.camera = camera
                    self.shouldRun = true
                    self.applyZoom(animated: false)
                    self.run()
                    continuation.resume(returning: camera.zoomRange)
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    func stop() {
        queue.async {
            self.shouldRun = false
            if self.session.isRunning { self.session.stopRunning() }
            self.eventSink.yield(.paused(reason: nil))
        }
    }

    /// Zoom as people see it, where 1 is the main lens.
    func setZoom(_ zoom: Double, animated: Bool) {
        queue.async {
            self.zoom = zoom
            self.applyZoom(animated: animated)
        }
    }

    /// 0 is normal, -1 is half as bright, 1 is twice as bright.
    func setExposure(_ bias: Double) {
        queue.async {
            self.change { device in
                let limits = device.minExposureTargetBias...device.maxExposureTargetBias
                device.setExposureTargetBias(min(max(Float(bias), limits.lowerBound), limits.upperBound))
            }
        }
    }

    /// Keeps each exposure short enough to stop movement.
    func setFreezesMotion(_ freezes: Bool) {
        queue.async {
            guard freezes != self.freezesMotion else { return }
            self.freezesMotion = freezes
            self.change { device in
                // Values outside the format's own limits crash the app.
                let format = device.activeFormat
                let short = min(max(CMTime(value: 1, timescale: 250), format.minExposureDuration), format.maxExposureDuration)
                device.activeMaxExposureDuration = freezes ? short : .invalid
            }
        }
    }

    /// Focuses and measures light at one place in the photo, and keeps following it. The
    /// front camera is left alone, because it already follows faces by itself.
    func setFocus(on place: PhotoPoint) {
        guard side == .back else { return }
        queue.async {
            self.change { device in
                // The sensor lies sideways in an upright phone.
                let spot = CGPoint(
                    x: min(max(place.y / 1000, 0), 1), y: min(max(1 - place.x / 1000, 0), 1)
                )
                if device.isFocusPointOfInterestSupported, device.isFocusModeSupported(.continuousAutoFocus) {
                    device.focusPointOfInterest = spot
                    device.focusMode = .continuousAutoFocus
                }
                if device.isExposurePointOfInterestSupported, device.isExposureModeSupported(.continuousAutoExposure) {
                    device.exposurePointOfInterest = spot
                    device.exposureMode = .continuousAutoExposure
                }
            }
        }
    }

    /// Waits until a lens change shows and the light has adjusted, for a second at most.
    func settle() async {
        try? await Task.sleep(for: .milliseconds(300))
        for _ in 0..<7 {
            let isAdjusting = await withCheckedContinuation { continuation in
                queue.async {
                    let device = self.camera?.device
                    continuation.resume(returning: device?.isAdjustingExposure == true || device?.isAdjustingFocus == true)
                }
            }
            guard isAdjusting else { return }
            try? await Task.sleep(for: .milliseconds(100))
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

    private func run() {
        if !session.isRunning { session.startRunning() }
        if session.isRunning { eventSink.yield(.running) }
    }

    private func applyZoom(animated: Bool) {
        guard let camera else { return }
        let factor = camera.zoomRange.factor(for: zoom)
        change { device in
            if animated {
                device.ramp(toVideoZoomFactor: factor, withRate: 6)
            } else {
                device.videoZoomFactor = factor
            }
        }
    }

    private func change(_ setting: (AVCaptureDevice) -> Void) {
        guard let device = camera?.device else { return }
        do {
            try device.lockForConfiguration()
            defer { device.unlockForConfiguration() }
            setting(device)
        } catch {
            eventSink.yield(.settingFailed(error))
        }
    }

    private func configure() throws -> (device: AVCaptureDevice, zoomRange: ZoomRange) {
        guard let device = Self.device(on: side) else { throw CameraError.unavailable(side) }
        let input = try AVCaptureDeviceInput(device: device)

        session.beginConfiguration()
        session.sessionPreset = .photo
        guard session.canAddInput(input), session.canAddOutput(output), session.canAddOutput(frames) else {
            session.commitConfiguration()
            throw CameraError.unavailable(side)
        }
        session.addInput(input)
        session.addOutput(output)
        session.addOutput(frames)
        frames.setSampleBufferDelegate(tracker, queue: tracker.queue)
        output.maxPhotoQualityPrioritization = .quality
        session.commitConfiguration()

        // The preset picks the active format on commit, so its limits are only valid now.
        let format = device.activeFormat
        let largest = format.supportedMaxPhotoDimensions.max {
            Int($0.width) * Int($0.height) < Int($1.width) * Int($1.height)
        }
        if let largest { output.maxPhotoDimensions = largest }

        if let connection = output.connection(with: .video), connection.isVideoRotationAngleSupported(90) {
            connection.videoRotationAngle = 90
        }
        // Only the preview acts as a mirror. Photos show people as others see them.
        for connection in [output.connection(with: .video), frames.connection(with: .video)] {
            guard let connection, connection.isVideoMirroringSupported else { continue }
            connection.automaticallyAdjustsVideoMirroring = false
            connection.isVideoMirrored = false
        }
        observeSession()

        let range = ZoomRange(
            mainLensFactor: Self.mainLensFactor(of: device),
            maximumFactor: format.videoMaxZoomFactor,
            // Straightening the wide lens trims its edges.
            widestView: Double(
                device.isGeometricDistortionCorrectionEnabled
                    ? format.geometricDistortionCorrectedVideoFieldOfView : format.videoFieldOfView
            )
        )
        return (device, range)
    }

    /// Prefers a back camera that covers both the 0.5x and 1x lenses and switches between
    /// them itself.
    private static func device(on side: CameraSide) -> AVCaptureDevice? {
        guard side == .back else {
            return AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .front)
        }
        let types: [AVCaptureDevice.DeviceType] = [
            .builtInTripleCamera, .builtInDualWideCamera, .builtInWideAngleCamera,
        ]
        return types.lazy.compactMap { AVCaptureDevice.default($0, for: .video, position: .back) }.first
    }

    private static func mainLensFactor(of device: AVCaptureDevice) -> Double {
        guard device.constituentDevices.first?.deviceType == .builtInUltraWideCamera,
              let switchOver = device.virtualDeviceSwitchOverVideoZoomFactors.first
        else { return 1 }
        return switchOver.doubleValue
    }

    private func finish(_ id: Int64, with result: Result<Data, Error>) {
        queue.async {
            self.pending.removeValue(forKey: id)?.resume(with: result)
        }
    }
}

// MARK: - Interruptions

private extension CameraService {
    func observeSession() {
        let center = NotificationCenter.default
        center.addObserver(
            self, selector: #selector(wasInterrupted),
            name: AVCaptureSession.wasInterruptedNotification, object: session
        )
        center.addObserver(
            self, selector: #selector(interruptionEnded),
            name: AVCaptureSession.interruptionEndedNotification, object: session
        )
        center.addObserver(
            self, selector: #selector(runtimeError),
            name: AVCaptureSession.runtimeErrorNotification, object: session
        )
    }

    @objc func wasInterrupted(_ notification: Notification) {
        let reason = notification.userInfo?[AVCaptureSessionInterruptionReasonKey] as? Int
        queue.async { self.eventSink.yield(.paused(reason: reason ?? 0)) }
    }

    @objc func interruptionEnded(_ notification: Notification) {
        queue.async {
            if self.shouldRun { self.run() }
        }
    }

    @objc func runtimeError(_ notification: Notification) {
        let error = notification.userInfo?[AVCaptureSessionErrorKey] as? AVError
        queue.async {
            self.eventSink.yield(.failed(error ?? CameraError.notRunning))
            // The system's media service restarted. Other errors could repeat forever if retried.
            if error?.code == .mediaServicesWereReset, self.shouldRun { self.run() }
        }
    }
}

// MARK: - Photo delivery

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
