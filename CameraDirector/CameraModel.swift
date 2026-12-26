import AVFoundation
import Observation
import UIKit

@MainActor
@Observable
final class CameraModel {
    private(set) var isReady = false
    private(set) var message = "Starting camera"
    private(set) var lastPhoto: UIImage?
    private(set) var zoom = 1.0
    private(set) var zoomRange: ZoomRange?

    var session: AVCaptureSession { service.session }

    private let service = CameraService()
    private let log = AppLog.shared

    /// Follows the camera until the calling task is cancelled.
    func followCamera() async {
        for await event in service.events { handle(event) }
    }

    func start() async {
        do {
            let range = try await service.start()
            if range != zoomRange {
                zoomRange = range
                log.add("Zoom \(range.minimum)x to \(range.maximum)x")
            }
        } catch {
            isReady = false
            fail("Camera", error)
        }
    }

    func stop() {
        isReady = false
        service.stop()
    }

    func setZoom(_ newZoom: Double, animated: Bool = false) {
        guard let zoomRange else { return }
        zoom = zoomRange.clamp(newZoom)
        service.setZoom(zoom, animated: animated)
    }

    func takePhoto() async {
        show("Taking photo")
        log.add("Zoom is \(zoom)x")
        do {
            let data = try await service.capturePhoto()
            let photo = UIImage(data: data)
            lastPhoto = await photo?.byPreparingThumbnail(ofSize: CGSize(width: 240, height: 320))
            try await PhotoLibrary.save(data)

            let width = Int((photo?.size.width ?? 0) * (photo?.scale ?? 1))
            let height = Int((photo?.size.height ?? 0) * (photo?.scale ?? 1))
            show("Saved to Photos, \(width) x \(height)")
        } catch {
            fail("Photo", error)
        }
    }

    private func handle(_ event: CameraEvent) {
        switch event {
        case .running:
            guard !isReady else { return }
            isReady = true
            show("Ready")
        case .paused(let reason):
            isReady = false
            message = "Camera paused"
            log.add("Camera paused, reason \(reason.map(String.init) ?? "app stopped it")")
        case .failed(let error):
            isReady = false
            fail("Camera", error)
        case .zoomFailed(let error):
            fail("Zoom", error)
        }
    }

    private func show(_ text: String) {
        message = text
        log.add(text)
    }

    private func fail(_ step: String, _ error: Error) {
        message = error.localizedDescription
        log.add("\(step) failed: \(error.localizedDescription) [\(error as NSError)]")
    }
}
