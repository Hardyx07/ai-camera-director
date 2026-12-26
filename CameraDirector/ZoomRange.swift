import GuidanceEngine

/// Converts between the zoom people see, such as 0.5x and 1x, and the camera's own
/// factor, which is always 1 on its widest lens.
struct ZoomRange: Equatable, Sendable {
    static let highestUseful = 5.0

    /// The camera's own factor when people see 1x. It is 2 on phones with a 0.5x lens.
    let mainLensFactor: Double
    let maximum: Double
    /// Degrees seen along the photo's long side at the widest zoom.
    let widestView: Double

    init(mainLensFactor: Double, maximumFactor: Double, widestView: Double) {
        self.mainLensFactor = mainLensFactor
        self.widestView = widestView
        maximum = min(maximumFactor / mainLensFactor, Self.highestUseful)
    }

    var minimum: Double { 1 / mainLensFactor }

    /// The zooms that use a lens at its natural width, widest first.
    var lenses: [Double] { minimum < 1 ? [minimum, 1] : [1] }

    func clamp(_ zoom: Double) -> Double { min(max(zoom, minimum), maximum) }

    func factor(for zoom: Double) -> Double { clamp(zoom) * mainLensFactor }

    /// Wide, so there is room to choose a framing.
    var forScanning: Double { max(minimum, 0.5) }

    func view(pitch: Double, at zoom: Double) -> ScanView {
        ScanView(pitch: pitch, longSide: widestView, zoomFactor: factor(for: zoom))
    }

    /// The lens a zoom belongs to, for highlighting its button.
    func lens(for zoom: Double) -> Double { lenses.last { $0 <= zoom } ?? minimum }
}
