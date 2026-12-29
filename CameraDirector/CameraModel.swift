import AVFoundation
import GuidanceEngine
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
    private var focus: PhotoPoint?

    var session: AVCaptureSession { service.session }

    let bodies: BodyTracker
    private let service: CameraService
    private let log = AppLog.shared

    init() {
        bodies = BodyTracker()
        service = CameraService(tracker: bodies)
    }

    /// Call once. Follows the camera until the calling task is cancelled.
    func followCamera() async {
        for await event in service.events { handle(event) }
    }

    func start() async {
        do {
            let range = try await service.start()
            if range != zoomRange {
                zoomRange = range
                log.add("Zoom \(range.minimum)x to \(range.maximum)x, sees \(Int(range.widestView))° at its widest")
            }
        } catch {
            isReady = false
            report("Camera", error)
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

    /// The settings a shot asks for. Colour and blur are added to the photo afterwards.
    func prepare(for shot: ShotPlan) {
        service.setExposure(shot.exposureBias)
        service.setFreezesMotion(shot.freezesMotion)
    }

    /// Follows the subject. Small movements are ignored, because each change makes the
    /// picture's brightness jump a little.
    func setFocus(on place: PhotoPoint) {
        if let focus, abs(focus.x - place.x) < 100, abs(focus.y - place.y) < 100 { return }
        focus = place
        service.setFocus(on: place)
    }

    /// Back to what the camera does by itself.
    func resetSettings() {
        service.setExposure(0)
        service.setFreezesMotion(false)
        if focus != nil { service.setFocus(on: PhotoPoint(x: 500, y: 500)) }
        focus = nil
    }

    func settle() async { await service.settle() }

    func takePhoto() async {
        show("Taking photo")
        log.add("Zoom is \(zoom)x")
        do {
            let data = try await service.capturePhoto()
            let photo = UIImage(data: data)
            await showThumbnail(of: photo)
            try await PhotoLibrary.save(data)

            let width = Int((photo?.size.width ?? 0) * (photo?.scale ?? 1))
            let height = Int((photo?.size.height ?? 0) * (photo?.scale ?? 1))
            show("Saved to Photos, \(width) x \(height)")
        } catch {
            report("Photo", error)
        }
    }

    /// Takes several photos in a row for choosing from. Does not save them.
    func takeBurst(of count: Int) async throws -> [Data] {
        log.add("Taking \(count) photos at \(zoom)x")
        return try await withThrowingTaskGroup(of: Data.self) { group in
            for _ in 0..<count { group.addTask { [service] in try await service.capturePhoto() } }
            var photos: [Data] = []
            var failure: Error?
            while let result = await group.nextResult() {
                switch result {
                case .success(let photo): photos.append(photo)
                case .failure(let error): failure = error
                }
            }
            // One good photo is enough.
            if photos.isEmpty { throw failure ?? CameraError.noPhotoData }
            return photos
        }
    }

    func capturePhoto() async throws -> Data { try await service.capturePhoto() }

    func showThumbnail(of photo: UIImage?) async {
        lastPhoto = await photo?.byPreparingThumbnail(ofSize: CGSize(width: 240, height: 320))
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
            report("Camera", error)
        case .settingFailed(let error):
            report("Camera setting", error)
        }
    }

    private func show(_ text: String) {
        message = text
        log.add(text)
    }

    func report(_ step: String, _ error: Error) {
        message = error.localizedDescription
        log.add("\(step) failed: \(error.localizedDescription) [\(error as NSError)]")
    }
}
