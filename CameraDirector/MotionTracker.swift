import CoreMotion

/// Follows which way the back camera points.
@MainActor
final class MotionTracker {
    /// Degrees from level, positive when tilted up.
    private(set) var pitch = 0.0
    /// Degrees turned since `resetTurn`, positive to the right.
    private(set) var turn = 0.0

    private let manager = CMMotionManager()
    private var lastTime: Double?

    func start() {
        guard manager.isDeviceMotionAvailable, !manager.isDeviceMotionActive else { return }
        lastTime = nil
        manager.deviceMotionUpdateInterval = 1 / 50
        manager.startDeviceMotionUpdates(to: .main) { [weak self] motion, _ in
            guard let motion else { return }
            MainActor.assumeIsolated { self?.follow(motion) }
        }
    }

    func stop() { manager.stopDeviceMotionUpdates() }

    func resetTurn() { turn = 0 }

    private func follow(_ motion: CMDeviceMotion) {
        // Gravity points down in the phone's own axes. The back camera looks along -z.
        let down = motion.gravity
        pitch = asin(min(max(down.z, -1), 1)) * 180 / .pi

        // Turning right is a positive rotation around the axis pointing down.
        if let lastTime {
            let rate = motion.rotationRate
            let speed = rate.x * down.x + rate.y * down.y + rate.z * down.z
            turn += speed * (motion.timestamp - lastTime) * 180 / .pi
        }
        lastTime = motion.timestamp
    }
}
