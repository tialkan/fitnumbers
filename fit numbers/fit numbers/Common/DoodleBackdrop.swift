//
//  DoodleBackdrop.swift
//  fit numbers
//
//  The hand-drawn layer the whole app floats on.
//
//  Drawn rather than shipped as an image: a vector canvas stays sharp at every
//  size, follows light/dark without a second asset, costs nothing in the
//  bundle, and tiles seamlessly because the layout is computed rather than
//  cropped. It also gives Liquid Glass something worth refracting — glass over
//  a flat fill barely reads as glass at all.
//
//  Placement is jittered but deterministic: the same seed always produces the
//  same scatter, so the background does not reshuffle on every redraw.
//

import SwiftUI

struct DoodleBackdrop: View {
    /// Kept deliberately quiet — this is texture, not content. Anything louder
    /// competes with the glass panels sitting on top of it.
    var opacity: Double = 0.055

    /// Cell size in points. Smaller means a denser doodle.
    private let cell: CGFloat = 74

    private static let glyphs = [
        "dumbbell", "figure.run", "figure.strengthtraining.traditional",
        "figure.core.training", "figure.flexibility", "figure.jumprope",
        "figure.cooldown", "flame", "stopwatch", "bolt", "trophy",
        "heart", "timer", "chart.line.uptrend.xyaxis", "scalemass",
        "bicycle", "figure.yoga", "shoeprints.fill", "drop", "medal",
    ]

    var body: some View {
        Canvas { context, size in
            let columns = Int(ceil(size.width / cell)) + 1
            let rows = Int(ceil(size.height / cell)) + 1

            for row in 0..<rows {
                for column in 0..<columns {
                    var rng = Self.noise(column, row)

                    // Skip roughly a fifth of the cells so the field breathes
                    // instead of reading as a regular grid.
                    if rng.next(1.0) < 0.2 { continue }

                    let index = Int(rng.next(Double(Self.glyphs.count)))
                    guard let symbol = context.resolveSymbol(id: index) else { continue }

                    let point = CGPoint(
                        x: CGFloat(column) * cell + cell * CGFloat(0.2 + rng.next(0.6)),
                        y: CGFloat(row) * cell + cell * CGFloat(0.2 + rng.next(0.6))
                    )
                    let angle = Angle.degrees(rng.next(50) - 25)
                    let scale = 0.75 + rng.next(0.5)

                    context.drawLayer { layer in
                        layer.translateBy(x: point.x, y: point.y)
                        layer.rotate(by: angle)
                        layer.scaleBy(x: scale, y: scale)
                        layer.draw(symbol, at: .zero)
                    }
                }
            }
        } symbols: {
            ForEach(Array(Self.glyphs.enumerated()), id: \.offset) { index, name in
                Image(systemName: name)
                    .font(.system(size: 26, weight: .light))
                    .tag(index)
            }
        }
        .foregroundStyle(.primary)
        .opacity(opacity)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// A tiny deterministic generator keyed on the cell's coordinates, so the
    /// scatter is stable across redraws and identical on every device.
    private static func noise(_ x: Int, _ y: Int) -> Noise {
        Noise(seed: UInt64(bitPattern: Int64(x &* 73_856_093 ^ y &* 19_349_663)) | 1)
    }

    struct Noise {
        private var state: UInt64
        init(seed: UInt64) { state = seed }

        /// Next value in `0..<upper`.
        mutating func next(_ upper: Double) -> Double {
            state ^= state << 13
            state ^= state >> 7
            state ^= state << 17
            return Double(state % 10_000) / 10_000 * upper
        }
    }
}
