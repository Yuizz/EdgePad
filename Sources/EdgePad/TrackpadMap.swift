import EdgePadCore
import SwiftUI

/// Drawing of the trackpad to scale: pick a zone by clicking it, and see the fingers live.
struct TrackpadMap: View {
    @ObservedObject var model: AppModel
    /// Points per millimeter.
    let scale: Double
    /// Shows the action names next to their symbols.
    var showsTitles = false

    var body: some View {
        let size = CGSize(width: 122 * scale, height: 74 * scale)
        let shape = RoundedRectangle(cornerRadius: 5 * scale, style: .continuous)
        ZStack(alignment: .topLeading) {
            shape.fill(LinearGradient(colors: [.primary.opacity(0.05), .primary.opacity(0.1)], startPoint: .top, endPoint: .bottom))
            ForEach(Zone.allCases, id: \.self) { zone in
                let frame = frame(of: zone, in: size)
                ZoneButton(model: model, zone: zone, cornerRadius: min(3.6 * scale, 12), title: showsTitles && !zone.isCorner)
                    .frame(width: frame.width, height: frame.height)
                    .offset(x: frame.minX, y: frame.minY)
            }
            VStack(spacing: 3) {
                Text(model.selectedZone.title).font(showsTitles ? .title3.weight(.semibold) : .callout.weight(.semibold))
                Text(model.summary(of: model.selectedZone)).font(showsTitles ? .callout : .caption).foregroundStyle(.secondary)
            }
            .multilineTextAlignment(.center)
            .frame(width: size.width, height: size.height)
            .allowsHitTesting(false)
            FingerDots(fingers: model.fingers, size: size)
        }
        .frame(width: size.width, height: size.height)
        .clipShape(shape)
        .overlay(shape.strokeBorder(.primary.opacity(0.16)))
        .shadow(color: .black.opacity(0.12), radius: 10, y: 4)
        .opacity(model.config.enabled ? 1 : 0.45)
    }

    private func frame(of zone: Zone, in size: CGSize) -> CGRect {
        let gap = 1.4 * scale
        // Drawn a bit wider than the real band so the symbol fits.
        let band = max(model.config.bandWidth * scale, 27)
        let corner = max(model.config.cornerSize * scale, band)
        let width = size.width - gap * 2, height = size.height - gap * 2
        let innerWidth = width - (corner + gap) * 2, innerHeight = height - (corner + gap) * 2
        let rect = switch zone {
        case .left: CGRect(x: 0, y: corner + gap, width: band, height: innerHeight)
        case .right: CGRect(x: width - band, y: corner + gap, width: band, height: innerHeight)
        case .top: CGRect(x: corner + gap, y: 0, width: innerWidth, height: band)
        case .bottom: CGRect(x: corner + gap, y: height - band, width: innerWidth, height: band)
        case .topLeft: CGRect(x: 0, y: 0, width: corner, height: corner)
        case .topRight: CGRect(x: width - corner, y: 0, width: corner, height: corner)
        case .bottomLeft: CGRect(x: 0, y: height - corner, width: corner, height: corner)
        case .bottomRight: CGRect(x: width - corner, y: height - corner, width: corner, height: corner)
        }
        return rect.offsetBy(dx: gap, dy: gap)
    }
}

private struct FingerDots: View {
    @ObservedObject var fingers: Fingers
    let size: CGSize

    var body: some View {
        ForEach(Array(fingers.positions.enumerated()), id: \.offset) { _, finger in
            Circle()
                .fill(RadialGradient(colors: [.accentColor.opacity(0.9), .accentColor.opacity(0)], center: .center, startRadius: 2, endRadius: 20))
                .frame(width: 40, height: 40)
                .position(x: finger.x * size.width, y: (1 - finger.y) * size.height)
        }
        .allowsHitTesting(false)
    }
}

private struct ZoneButton: View {
    @ObservedObject var model: AppModel
    let zone: Zone
    let cornerRadius: Double
    let title: Bool
    @State private var hovering = false

    var body: some View {
        let selected = model.selectedZone == zone
        let symbol = model.summarySymbol(of: zone)
        let inherited = zone.gestures.allSatisfy { model.inherits($0, on: zone) }
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        Button { withAnimation(.snappy(duration: 0.2)) { model.selectedZone = zone } } label: {
            shape
                .fill(selected ? AnyShapeStyle(Color.accentColor.opacity(0.32)) : AnyShapeStyle(.primary.opacity(hovering ? 0.15 : 0.08)))
                .overlay { if inherited, !selected { shape.strokeBorder(.primary.opacity(0.3), style: StrokeStyle(lineWidth: 1, dash: [3, 3])) } }
                .overlay { if selected { shape.strokeBorder(Color.accentColor, lineWidth: 1.5) } }
                .overlay {
                    HStack(spacing: 6) {
                        Image(systemName: symbol ?? (model.editedApp == nil || inherited ? "plus" : "nosign")).font(.system(size: 13, weight: .medium)).opacity(symbol == nil ? 0.35 : 1)
                        if title, symbol != nil { Text(model.summary(of: zone)).font(.system(size: 12, weight: .medium)).lineLimit(1) }
                    }
                    .fixedSize()
                    .rotationEffect(title ? angle : .zero)
                    .opacity(inherited ? 0.5 : 1)
                }
                .contentShape(shape)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help("\(zone.title): \(model.summary(of: zone))")
        .accessibilityLabel("\(zone.title), \(model.summary(of: zone))")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var angle: Angle {
        switch zone {
        case .left: .degrees(-90)
        case .right: .degrees(90)
        default: .zero
        }
    }
}
