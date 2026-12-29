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
    /// What to look for. `heads` is for selfies, where only the head is sure to be in view.
    enum Target { case nothing, bodies, heads }

    /// Supports one listener.
    let sightings: AsyncStream<Sighting>
    private let sink: AsyncStream<Sighting>.Continuation

    /// The camera must deliver frames here. Everything below is only touched on it.
    let queue = DispatchQueue(label: "camera.bodies", qos: .userInitiated)
    private let interval = 0.08
    private var target = Target.nothing
    private var lastTime = 0.0
    private var hasReportedFailure = false

    override init() {
        (sightings, sink) = AsyncStream<Sighting>.makeStream(bufferingPolicy: .bufferingNewest(1))
        super.init()
    }

    deinit { sink.finish() }

    /// Use `nothing` whenever possible, because looking warms the phone and uses battery.
    func look(for target: Target) {
        queue.async { self.target = target }
    }
}

extension BodyTracker: AVCaptureVideoDataOutputSampleBufferDelegate {
    func captureOutput(
        _ output: AVCaptureOutput, didOutput buffer: CMSampleBuffer, from connection: AVCaptureConnection
    ) {
        guard target != .nothing else { return }
        let time = buffer.presentationTimeStamp.seconds
        guard time - lastTime >= interval else { return }
        lastTime = time
        do {
            // Both sensors are mounted sideways, so an upright phone sends rotated frames. The
            // front one is also mirrored here, so places match the preview.
            let isFront = connection.inputPorts.first?.sourceDevicePosition == .front
            let handler = VNImageRequestHandler(cmSampleBuffer: buffer, orientation: isFront ? .leftMirrored : .right)
            let figures = try target == .heads
                ? BodyDetector.closeUps(with: handler) : BodyDetector.bodies(with: handler)
            sink.yield(Sighting(time: time, bodies: figures))
        } catch {
            guard !hasReportedFailure else { return }
            hasReportedFailure = true
            Task { @MainActor in AppLog.shared.add("Body tracking failed: \(error)") }
        }
    }
}
