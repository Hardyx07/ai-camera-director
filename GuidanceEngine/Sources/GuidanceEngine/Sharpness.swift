/// How much fine detail a greyscale picture holds. Only comparable between pictures of
/// the same scene and size.
public func sharpness(of pixels: [UInt8], width: Int) -> Double {
    let height = width > 0 ? pixels.count / width : 0
    guard width > 2, height > 2 else { return 0 }

    // Variance of the Laplacian: how much each pixel differs from its neighbours.
    var sum = 0.0
    var sumOfSquares = 0.0
    pixels.withUnsafeBufferPointer { pixel in
        for y in 1..<(height - 1) {
            for x in 1..<(width - 1) {
                let i = y * width + x
                let edge = Double(
                    4 * Int(pixel[i]) - Int(pixel[i - 1]) - Int(pixel[i + 1])
                        - Int(pixel[i - width]) - Int(pixel[i + width])
                )
                sum += edge
                sumOfSquares += edge * edge
            }
        }
    }
    let count = Double((width - 2) * (height - 2))
    let mean = sum / count
    return sumOfSquares / count - mean * mean
}
