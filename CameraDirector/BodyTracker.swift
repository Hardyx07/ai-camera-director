import AVFoundation
import GuidanceEngine
import Vision

struct Sighting: Sendable {
    /// Seconds on the camera's clock.
    let time: Double
    let bodies: [Figure]
}

/// Watches the live picture for people. Only the newest sighting is kept.
final class BodyTracker: NSObject, @unchecked Sendable {
    /// Supports one listener.
    let sightings: AsyncStream<Sighting>
    private let sink: AsyncStream<Sighting>.Continuation

    /// The camera must deliver frames here. Everything below is only touched on it.
    let queue = DispatchQueue(label: "camera.bodies", qos: .userInitiated)
    private let interval = 0.08
    private var isOn = false
    private var lastTime = 0.0
    private var hasReportedFailure = false

    override init() {
        (sightings, sink) = AsyncStream<Sighting>.makeStream(bufferingPolicy: .bufferingNewest(1))
        super.init()
    }

    deinit { sink.finish() }

    /// Stays off unless needed, because it warms the phone and uses battery.
    func setOn(_ isOn: Bool) {
        queue.async { self.isOn = isOn }
    }
}

extension BodyTracker: AVCaptureVideoDataOutputSampleBufferDelegate {
    func captureOutput(
        _ output: AVCaptureOutput, didOutput buffer: CMSampleBuffer, from connection: AVCaptureConnection
    ) {
        guard isOn else { return }
        let time = buffer.presentationTimeStamp.seconds
        guard time - lastTime >= interval else { return }
        lastTime = time
        do {
            // The back sensor is mounted sideways, so an upright phone sends rotated frames.
            let handler = VNImageRequestHandler(cmSampleBuffer: buffer, orientation: .right)
            sink.yield(Sighting(time: time, bodies: try BodyDetector.bodies(with: handler)))
        } catch {
            guard !hasReportedFailure else { return }
            hasReportedFailure = true
            Task { @MainActor in AppLog.shared.add("Body tracking failed: \(error)") }
        }
    }
}
