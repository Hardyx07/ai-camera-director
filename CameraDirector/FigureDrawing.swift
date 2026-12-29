import GuidanceEngine
import SwiftUI

extension GraphicsContext {
    /// Draws a body as a simple rounded figure over the photo area.
    func drawFigure(_ body: Figure, in size: CGSize, color: Color) {
        let thickness = body.box.height / 1000 * size.height * 0.035
        let place = { (point: PhotoPoint) in
            CGPoint(x: point.x / 1000 * size.width, y: point.y / 1000 * size.height)
        }

        var bones = Path()
        for limb in Limb.allCases { bones.addLine(through: limb.joints, of: body, place) }
        bones.addLine(through: [.leftShoulder, .rightShoulder, .rightHip, .leftHip, .leftShoulder], of: body, place)
        stroke(bones, with: .color(color), style: .init(lineWidth: thickness, lineCap: .round, lineJoin: .round))

        if let head = body.joints[.nose] ?? body.joints[.leftEar] ?? body.joints[.rightEar] {
            let center = place(head), radius = thickness * 1.6
            let circle = CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)
            fill(Path(ellipseIn: circle), with: .color(color))
        }
    }

    func drawLimb(_ limb: Limb, of body: Figure, in size: CGSize, color: Color) {
        var bones = Path()
        bones.addLine(through: limb.joints, of: body) {
            CGPoint(x: $0.x / 1000 * size.width, y: $0.y / 1000 * size.height)
        }
        stroke(bones, with: .color(color), style: .init(lineWidth: 10, lineCap: .round, lineJoin: .round))
    }
}

private extension Path {
    /// Joins the joints that can be seen, leaving a gap where one is missing.
    mutating func addLine(through joints: [BodyJoint], of body: Figure, _ place: (PhotoPoint) -> CGPoint) {
        var isDrawing = false
        for joint in joints {
            guard let point = body.joints[joint] else {
                isDrawing = false
                continue
            }
            if isDrawing { addLine(to: place(point)) } else { move(to: place(point)) }
            isDrawing = true
        }
    }
}

/// Where the subject should stand, and the limb to move.
struct ShotOutline: View {
    let shot: ShotPlan
    let pose: Pose?
    /// Draws an oval for the head alone.
    var isSelfie = false
    var guidance: Guidance?

    var body: some View {
        Canvas { context, size in
            if let target = shot.subjectBox {
                if let pose {
                    context.drawFigure(pose.body.placed(in: target), in: size, color: .white.opacity(0.6))
                } else {
                    let frame = CGRect(
                        x: target.left / 1000 * size.width, y: target.top / 1000 * size.height,
                        width: target.width / 1000 * size.width, height: target.height / 1000 * size.height
                    )
                    context.stroke(
                        isSelfie ? Path(ellipseIn: frame) : Path(roundedRect: frame, cornerRadius: size.width * 0.05),
                        with: .color(.white.opacity(0.7)), style: .init(lineWidth: 2, dash: [8, 6])
                    )
                }
            }
            if let limb = guidance?.instruction.limb, let subject = guidance?.subject {
                context.drawLimb(limb, of: subject, in: size, color: .yellow)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// A body over the photo area.
struct FigureOutline: View {
    let figure: Figure

    var body: some View {
        Canvas { $0.drawFigure(figure, in: $1, color: .green.opacity(0.8)) }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}
