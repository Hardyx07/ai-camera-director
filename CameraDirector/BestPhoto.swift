import GuidanceEngine
import Vision

/// Picks the best of a few photos of the same moment.
enum BestPhoto {
    static func pick(from photos: [Data]) async -> Data? {
        guard photos.count > 1 else { return photos.first }
        let scores = photos.map(score)
        let sharpest = max(scores.map(\.sharpness).max() ?? 1, .leastNonzeroMagnitude)
        let totals = scores.map { $0.sharpness / sharpest + $0.face }
        let best = totals.indices.max { totals[$0] < totals[$1] } ?? 0
        let summary = totals.map { $0.formatted(.number.precision(.fractionLength(2))) }.joined(separator: ", ")
        await AppLog.shared.add("Kept photo \(best + 1) of \(photos.count), scores \(summary)")
        return photos[best]
    }

    /// Face quality runs 0-1 and covers blinking, blur and lighting.
    private static func score(_ photo: Data) -> (sharpness: Double, face: Double) {
        guard let image = uprightImage(from: photo, longestSide: 1024) else { return (0, 0) }
        let faces = VNDetectFaceCaptureQualityRequest()
        try? VNImageRequestHandler(cgImage: image, orientation: .up).perform([faces])
        let nearest = (faces.results ?? []).max { $0.boundingBox.height < $1.boundingBox.height }
        return (sharpness(of: greyPixels(of: image), width: image.width), Double(nearest?.faceCaptureQuality ?? 0))
    }

    private static func greyPixels(of image: CGImage) -> [UInt8] {
        var pixels = [UInt8](repeating: 0, count: image.width * image.height)
        pixels.withUnsafeMutableBytes { bytes in
            let context = CGContext(
                data: bytes.baseAddress, width: image.width, height: image.height, bitsPerComponent: 8,
                bytesPerRow: image.width, space: CGColorSpaceCreateDeviceGray(),
                bitmapInfo: CGImageAlphaInfo.none.rawValue
            )
            context?.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        }
        return pixels
    }
}
