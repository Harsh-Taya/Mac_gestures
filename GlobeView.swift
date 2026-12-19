// GlobeView.swift
// The app switcher's look: cards arranged around an invisible globe that turns sideways.
// The card in front is big; its two neighbours are smaller and tilted away; the rest are hidden.

import SwiftUI

struct GlobeView: View {
    @ObservedObject var model = SwitcherModel.shared

    private let stepAngle = 40.0        // degrees between neighbouring cards on the globe
    private let radius: CGFloat = 520   // how big the invisible globe is
    private let tiltSign = 1.0          // 1.0: side cards curve away like a globe; -1.0: inward like a bowl

    var body: some View {
        ZStack {
            ForEach(Array(model.cards.enumerated()), id: \.element.id) { index, card in
                let d = offset(of: index)                   // 0 = front, ±1 = neighbours
                let angle = d * stepAngle
                let radians = angle * .pi / 180
                let depth = cos(radians)                    // 1 at the front, smaller at the sides

                SwitcherCard(card: card, highlighted: abs(d) < 0.5)
                    .scaleEffect(0.45 + 0.55 * max(0, depth))
                    .rotation3DEffect(.degrees(tiltSign * angle), axis: (x: 0, y: 1, z: 0), perspective: 0.6)
                    .offset(x: radius * CGFloat(sin(radians)))
                    .opacity(opacity(for: d))
                    .zIndex(depth)
            }
        }
        .frame(width: 1200, height: 520)
    }

    // Where card `index` sits relative to the front, going the short way round the globe
    private func offset(of index: Int) -> Double {
        let n = Double(model.cards.count)
        guard n > 0 else { return 0 }
        var d = (Double(index) - model.rotation).truncatingRemainder(dividingBy: n)
        if d < -n / 2 { d += n } else if d >= n / 2 { d -= n }
        return d
    }

    // Front card and its two neighbours fully visible; anything further fades out
    private func opacity(for d: Double) -> Double {
        let a = abs(d)
        return a <= 1 ? 1 : max(0, 1 - (a - 1) / 0.5)
    }
}

// One glass card: the window preview (or app icon) with the app's name under it
struct SwitcherCard: View {
    let card: SwitcherModel.Card
    let highlighted: Bool

    var body: some View {
        VStack(spacing: 12) {
            ZStack {
                if let preview = card.preview {
                    Image(nsImage: preview)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                } else {
                    Image(nsImage: card.icon)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(width: 110, height: 110)
                }
            }
            .frame(width: 360, height: 225)
            .background(.ultraThinMaterial)
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .strokeBorder(Color.white.opacity(highlighted ? 0.7 : 0.25),
                                  lineWidth: highlighted ? 2 : 1)
            )
            .shadow(color: Color.black.opacity(0.35), radius: 20, x: 0, y: 10)

            HStack(spacing: 8) {
                Image(nsImage: card.icon)
                    .resizable()
                    .frame(width: 24, height: 24)
                Text(card.name)
                    .font(.system(size: 14, weight: .semibold))
                    .lineLimit(1)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 7)
            .background(Capsule().fill(.ultraThinMaterial))
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.25), lineWidth: 0.5))
        }
    }
}
