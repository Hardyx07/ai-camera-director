import CoreImage
import CoreImage.CIFilterBuiltins
import GuidanceEngine
import ImageIO
import Vision

/// Makes the finished copy of a photo: background blur and colour. The original is never
/// changed.
enum PhotoFinish {
    struct Failure: LocalizedError {
        var errorDescription: String? { "The photo could not be finished" }
    }

    private static let context = CIContext()

    /// Returns nil when the shot asks for nothing, or when nobody is there to keep sharp.
    static func copy(of photo: Data, for shot: ShotPlan) async throws -> Data? {
        let isTinted = abs(shot.warmth) >= 0.05
        guard shot.blursBackground || isTinted else { return nil }
        guard let original = CIImage(data: photo, options: [.applyOrientationProperty: true]) else { throw Failure() }

        var picture = original
        var isBlurred = false
        if shot.blursBackground {
            if let people = try findPeople(in: original) {
                picture = blurringBackground(of: picture, around: people)
                isBlurred = true
            } else {
                await AppLog.shared.add("Nobody found to keep sharp, so no blur")
            }
        }
        if isTinted { picture = tinted(picture, warmth: shot.warmth) }
        guard isBlurred || isTinted else { return nil }
        return try file(picture, like: original)
    }

    /// Blurs everything except the people, where `people` is white.
    static func blurringBackground(of picture: CIImage, around people: CIImage) -> CIImage {
        let area = picture.extent

        // Cut the people out first, a little generously. Otherwise their colours would
        // spread into the blur and leave a glow around them.
        let wider = CIFilter.morphologyMaximum()
        wider.inputImage = people
        wider.radius = Float(area.width * 0.003)
        let scenery = blend(CIImage(color: .clear).cropped(to: area), over: picture, where: wider.outputImage ?? people)

        // Dividing by the blurred transparency fills the hole with nearby background.
        let blurred = scenery
            .clampedToExtent()
            .applyingGaussianBlur(sigma: area.width * 0.009)
            .cropped(to: area)
            .unpremultiplyingAlpha()
            .settingAlphaOne(in: area)
        return blend(picture, over: blurred, where: people)
    }

    /// Positive is warmer: more red, less blue.
    static func tinted(_ picture: CIImage, warmth: Double) -> CIImage {
        let matrix = CIFilter.colorMatrix()
        matrix.inputImage = picture
        matrix.rVector = CIVector(x: 1 + 0.12 * warmth, y: 0, z: 0, w: 0)
        matrix.bVector = CIVector(x: 0, y: 0, z: 1 - 0.18 * warmth, w: 0)
        return matrix.outputImage ?? picture
    }

    /// Swaps left and right, so that a selfie matches the preview.
    static func mirrored(_ picture: CGImage) -> CGImage? {
        render(CIImage(cgImage: picture).oriented(.upMirrored))
    }

    static func render(_ picture: CIImage) -> CGImage? {
        context.createCGImage(picture, from: picture.extent)
    }

    private static func blend(_ top: CIImage, over bottom: CIImage, where mask: CIImage) -> CIImage {
        let filter = CIFilter.blendWithRedMask()
        filter.inputImage = top
        filter.backgroundImage = bottom
        filter.maskImage = mask
        return filter.outputImage ?? bottom
    }

    /// White where there are people, at the picture's size. Nil when there are none.
    private static func findPeople(in picture: CIImage) throws -> CIImage? {
        let request = VNGeneratePersonSegmentationRequest()
        request.qualityLevel = .accurate
        request.outputPixelFormat = kCVPixelFormatType_OneComponent8
        try VNImageRequestHandler(ciImage: picture, orientation: .up).perform([request])
        guard let buffer = request.results?.first?.pixelBuffer, coverage(of: buffer) > 0.02 else { return nil }

        // The mask holds amounts, not colours, so it must not be colour corrected.
        let mask = CIImage(cvPixelBuffer: buffer, options: [.colorSpace: NSNull()])
        return mask.transformed(by: CGAffineTransform(
            scaleX: picture.extent.width / mask.extent.width, y: picture.extent.height / mask.extent.height
        ))
    }

    /// The share of the picture that is people, 0 to 1.
    private static func coverage(of mask: CVPixelBuffer) -> Double {
        CVPixelBufferLockBaseAddress(mask, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(mask, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(mask) else { return 0 }
        let width = CVPixelBufferGetWidth(mask), height = CVPixelBufferGetHeight(mask)
        let rowLength = CVPixelBufferGetBytesPerRow(mask)
        var sum = 0
        for y in 0..<height {
            let row = base.advanced(by: y * rowLength).assumingMemoryBound(to: UInt8.self)
            for x in 0..<width { sum += Int(row[x]) }
        }
        return Double(sum) / Double(255 * max(width * height, 1))
    }

    private static func file(_ picture: CIImage, like original: CIImage) throws -> Data {
        // The pixels are upright now, so the note that says how to turn them must go.
        var notes = original.properties
        notes[kCGImagePropertyOrientation as String] = 1
        if var tiff = notes[kCGImagePropertyTIFFDictionary as String] as? [String: Any] {
            tiff[kCGImagePropertyTIFFOrientation as String] = 1
            notes[kCGImagePropertyTIFFDictionary as String] = tiff
        }
        let quality = CIImageRepresentationOption(rawValue: kCGImageDestinationLossyCompressionQuality as String)
        guard let space = original.colorSpace ?? CGColorSpace(name: CGColorSpace.displayP3),
              let data = context.heifRepresentation(
                  of: picture.settingProperties(notes), format: .RGBA8, colorSpace: space, options: [quality: 0.9]
              )
        else { throw Failure() }
        return data
    }
}
