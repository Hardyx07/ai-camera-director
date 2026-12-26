import GuidanceEngine
import ImageIO
import UniformTypeIdentifiers

/// Makes the small copy of a scan that may leave the phone.
enum UploadPicture {
    struct Failure: LocalizedError {
        var errorDescription: String? { "The picture could not be prepared" }
    }

    /// Throws rather than returning a picture whose faces might not be hidden.
    static func make(from picture: CGImage) async throws -> Data {
        let heads = try BodyDetector.heads(in: picture)
        await AppLog.shared.add("Hid \(heads.count) faces")
        let safe = try hiding(heads, in: picture, longestSide: 1024)

        // Written from bare pixels, so no location or other camera details come along.
        let data = NSMutableData()
        guard let file = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else {
            throw Failure()
        }
        CGImageDestinationAddImage(file, safe, [kCGImageDestinationLossyCompressionQuality: 0.75] as CFDictionary)
        guard CGImageDestinationFinalize(file) else { throw Failure() }
        return data as Data
    }

    /// Replaces each area with a smear of 16 colours, which cannot be undone.
    static func hiding(_ areas: [Box], in picture: CGImage, longestSide: Int) throws -> CGImage {
        let scale = min(1, Double(longestSide) / Double(max(picture.width, picture.height)))
        let bounds = CGRect(
            x: 0, y: 0, width: (Double(picture.width) * scale).rounded(), height: (Double(picture.height) * scale).rounded()
        )
        let canvas = try makeCanvas(bounds.size)
        canvas.draw(picture, in: bounds)
        guard let small = canvas.makeImage() else { throw Failure() }

        for area in areas {
            // Pictures are cropped from the top left, but drawn from the bottom left.
            let crop = CGRect(
                x: area.left / 1000 * bounds.width, y: area.top / 1000 * bounds.height,
                width: area.width / 1000 * bounds.width, height: area.height / 1000 * bounds.height
            ).integral.intersection(bounds)
            guard !crop.isEmpty else { continue }

            let smear = try makeCanvas(CGSize(width: 4, height: 4))
            guard let part = small.cropping(to: crop) else { throw Failure() }
            smear.draw(part, in: CGRect(x: 0, y: 0, width: 4, height: 4))
            guard let colours = smear.makeImage() else { throw Failure() }
            canvas.draw(colours, in: CGRect(
                x: crop.minX, y: bounds.height - crop.maxY, width: crop.width, height: crop.height
            ))
        }
        guard let result = canvas.makeImage() else { throw Failure() }
        return result
    }

    private static func makeCanvas(_ size: CGSize) throws -> CGContext {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB), let context = CGContext(
            data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: 0,
            space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ) else { throw Failure() }
        context.interpolationQuality = .high
        return context
    }
}
