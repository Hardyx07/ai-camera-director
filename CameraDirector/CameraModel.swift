import AVFoundation
import Observation
import UIKit

@MainActor
@Observable
final class CameraModel {
    private(set) var isReady = false
    private(set) var message = "Starting camera"
    private(set) var lastPhoto: UIImage?

    var session: AVCaptureSession { service.session }

    private let service = CameraService()
    private let log = AppLog.shared

    func start() async {
        do {
            try await service.start()
            isReady = true
            show("Ready")
        } catch {
            isReady = false
            fail("Camera", error)
        }
    }

    func stop() {
        isReady = false
        service.stop()
        log.add("Camera stopped")
    }

    func takePhoto() async {
        show("Taking photo")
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

    private func show(_ text: String) {
        message = text
        log.add(text)
    }

    private func fail(_ step: String, _ error: Error) {
        message = error.localizedDescription
        log.add("\(step) failed: \(error.localizedDescription) [\(error as NSError)]")
    }
}
