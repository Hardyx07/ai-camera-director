import SwiftUI

/// One button per lens. The active one shows the exact zoom.
struct ZoomControl: View {
    let zoom: Double
    let range: ZoomRange
    let select: (Double) -> Void

    var body: some View {
        HStack(spacing: 4) {
            ForEach(range.lenses, id: \.self) { lens in
                let isActive = lens == range.lens(for: zoom)
                Button { select(lens) } label: {
                    Text(label(for: isActive ? zoom : lens))
                        .font(.footnote.weight(.semibold).monospacedDigit())
                        .foregroundStyle(isActive ? .yellow : .white)
                        .frame(width: 48, height: 44)
                        .contentShape(.rect)
                }
                .accessibilityLabel("Zoom \(label(for: lens))")
                .accessibilityAddTraits(isActive ? .isSelected : [])
            }
        }
        .padding(.horizontal, 6)
        .background(.black.opacity(0.5), in: .capsule)
    }

    private func label(for zoom: Double) -> String {
        zoom.formatted(.number.precision(.fractionLength(0...1))) + "×"
    }
}
