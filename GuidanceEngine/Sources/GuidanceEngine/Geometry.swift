/// A place in the photo. Both axes run 0-1000 from the top left corner.
public struct PhotoPoint: Codable, Equatable, Sendable {
    public var x: Double
    public var y: Double

    public init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }
}

/// An area of a photo or scan, 0-1000 on both axes. In JSON: `[ymin, xmin, ymax, xmax]`.
public struct Box: Equatable, Sendable {
    public var top: Double
    public var left: Double
    public var bottom: Double
    public var right: Double

    public init(top: Double, left: Double, bottom: Double, right: Double) {
        self.top = top
        self.left = left
        self.bottom = bottom
        self.right = right
    }

    public static let full = Box(top: 0, left: 0, bottom: 1000, right: 1000)

    public var width: Double { right - left }
    public var height: Double { bottom - top }
    public var center: PhotoPoint { PhotoPoint(x: (left + right) / 2, y: (top + bottom) / 2) }

    /// True when the photo's top or bottom edge cuts the area off.
    public var isCutOff: Bool { top <= 15 || bottom >= 985 }

    /// Shared area divided by combined area: 1 for the same box, 0 for no overlap.
    public func overlap(with other: Box) -> Double {
        let width = min(right, other.right) - max(left, other.left)
        let height = min(bottom, other.bottom) - max(top, other.top)
        guard width > 0, height > 0 else { return 0 }
        let shared = width * height
        return shared / (self.width * self.height + other.width * other.height - shared)
    }
}

extension Box: Codable {
    public init(from decoder: Decoder) throws {
        var values = try decoder.unkeyedContainer()
        top = try values.decode(Double.self)
        left = try values.decode(Double.self)
        bottom = try values.decode(Double.self)
        right = try values.decode(Double.self)
        guard values.isAtEnd, top < bottom, left < right else {
            throw DecodingError.dataCorruptedError(
                in: values, debugDescription: "A box needs ymin < ymax and xmin < xmax"
            )
        }
    }

    public func encode(to encoder: Encoder) throws {
        var values = encoder.unkeyedContainer()
        for value in [top, left, bottom, right] { try values.encode(value) }
    }
}

/// Photos are always 3:4 portrait, so one step across is shorter than one step down.
let photoWidthToHeight = 0.75
